module smtp

import domain
import encoding.base64
import net
import os
import protocols.mime
import protocols.wire
import time

// serve plays an SMTP server for one connection and returns what it received.
// `replies` replaces the answer to the commands that start with its key.
fn serve(mut listener net.TcpListener, replies map[string]string, received chan string) {
	mut conn := listener.accept() or {
		received <- 'accept: ${err}'
		return
	}
	conn.set_read_timeout(5 * time.second)
	mut log := ''
	mut in_data := false
	conn.write_string('220-welcome\r\n220 test\r\n') or {}
	for {
		line := conn.read_line()
		if line == '' {
			break
		}
		log += line
		mut command := line.trim_space()
		if in_data {
			if command != '.' {
				continue
			}
			in_data = false
			command = 'END'
		}
		mut answer := match command {
			'DATA' { '354 go' }
			'QUIT' { '221 bye' }
			else { '250 ok' }
		}
		for prefix, reply in replies {
			if command.starts_with(prefix) {
				answer = reply
			}
		}
		if answer == '' {
			break
		}
		in_data = answer.starts_with('354')
		conn.write_string(answer + '\r\n') or {}
		if command == 'QUIT' {
			break
		}
	}
	conn.close() or {}
	received <- log
}

fn sample() domain.Email {
	return domain.Email{
		message_id: '<new@example.com>'
		from:       domain.EmailAddress{'Équipe', 'me@example.com'}
		to:         [domain.EmailAddress{'Dupont; Jean', 'a@example.com'},
			domain.EmailAddress{'', 'b@example.com'}]
		cc:         [domain.EmailAddress{'', 'c@example.com'}]
		bcc:        [domain.EmailAddress{'', 'hidden@example.com'},
			domain.EmailAddress{'', 'a@example.com'}]
		subject:    'Été'
		body_text:  'Hello'
		date:       time.now()
	}
}

// exchange sends `message` to the fake server; returns the exchange and the
// failure, if any.
fn exchange(message string, replies map[string]string) !(string, string) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	defer {
		listener.close() or {}
	}
	listener.set_accept_timeout(5 * time.second)
	port := listener.addr()!.port()!
	received := chan string{cap: 1}
	spawn serve(mut listener, replies, received)
	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: int(port) })
	mut failure := ''
	client.send(sample(), message.bytes(), '') or { failure = err.msg() }
	return <-received, failure
}

fn test_send_delivers_to_everyone_once() {
	log, failure := exchange('Subject: x\r\n\r\n.point\r\n..\r\nend', {
		'EHLO': '250-test\r\n250 SIZE 1000'
	})!
	assert failure == ''
	for address in ['a', 'b', 'c', 'hidden'] {
		assert log.contains('RCPT TO:<${address}@example.com>\r\n'), log
	}
	assert log.count('RCPT TO:') == 4
	assert log.contains('MAIL FROM:<me@example.com> SIZE=29\r\n')
	assert log.ends_with('DATA\r\nSubject: x\r\n\r\n..point\r\n...\r\nend\r\n.\r\nQUIT\r\n')
}

fn test_refusals_are_explained() {
	mut log, mut failure := exchange('x', {
		'RCPT TO:<c@': '550-unknown\r\n550 here'
	})!
	assert failure.contains('c@example.com') && failure.contains('550 unknown here')
	assert !log.contains('DATA'), 'nothing is sent if a recipient is refused'
	log, failure = exchange('x', {
		'END': '554 spam'
	})!
	assert failure == 'message refused: 554 spam'
	log, failure = exchange('x', {
		'END': ''
	})!
	assert failure.contains('may have been sent')
	log, failure = exchange('x', {
		'QUIT': ''
	})!
	assert failure == '', 'the message was accepted'
	log, failure = exchange('x', {
		'EHLO': 'gibberish'
	})!
	assert failure == 'SMTP response not understood'
}

fn test_password_is_refused_without_tls() {
	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: 1, username: 'me' })
	client.send(sample(), [], 'secret') or {
		assert err.msg().contains('not encrypted')
		return
	}
	assert false
}

fn test_invalid_recipients_are_refused() {
	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: 1 })
	mut nobody := sample()
	nobody.to = []
	nobody.cc = []
	nobody.bcc = []
	mut emails := [nobody]
	for address in ['a@example.com;intruder@example.com', 'a@b\r\nDATA', 'a@b> SIZE=1', 'é@example.com',
		'nobody'] {
		mut injected := sample()
		injected.bcc = [domain.EmailAddress{'', address}]
		emails << injected
	}
	for email in emails {
		client.send(email, [], '') or {
			assert err.msg().contains('invalid') || err.msg().contains('no recipient')
				|| err.msg().contains('accents')
			continue
		}
		assert false
	}
}

fn test_compose() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_message_${os.getpid()}.txt')
	os.write_file(path, 'content')!
	defer {
		os.rm(path) or {}
	}
	mut email := sample()
	email.subject = 'Été\r\nX-Intruder: 1'
	email.in_reply_to = '<parent@example.com>'
	email.references = ['<root@example.com>', '<x@y>\r\nX-Intruder: 2', '<parent@example.com>']
	email.attachments = [domain.Attachment{ filename: 'été.txt', local_path: path }]
	message := compose(email)!
	text := message.bytestr()
	headers := text.all_before('\r\n\r\n')
	assert headers.contains('To: "Dupont; Jean" <a@example.com>,\r\n b@example.com\r\n')
	assert headers.contains('Cc: c@example.com\r\n')
	assert headers.contains('\r\nMessage-ID: <new@example.com>\r\n')
	assert headers.contains('\r\nIn-Reply-To: <parent@example.com>\r\nReferences: <root@example.com>\r\n <parent@example.com>\r\n')
	assert !headers.contains('\r\nX-Intruder')
	assert mime.decode_header(headers.all_after('Subject: ').all_before('\r\nMIME')) == 'Été  X-Intruder: 1'
	assert text.contains('\r\nSGVsbG8=\r\n')
	assert text.contains('\r\n' + base64.encode_str('content') + '\r\n')
	assert message.all(it < 128)
	assert !text.replace('\r\n', '').contains_any('\r\n')

	// Bcc only appears in the sender's copy.
	assert !text.contains('hidden@example.com')
	assert sent_copy(email, message)!.bytestr() == 'Bcc: hidden@example.com,\r\n a@example.com\r\n' + text

	email.attachments[0].local_path = '/nonexistent/x'
	if _ := compose(email) {
		assert false
	}
	email.attachments = []
	email.body_html = '<p>x</p>'
	if _ := compose(email) {
		assert false, 'HTML must not be lost silently'
	}
	hidden := domain.Email{
		...sample()
		to: []
		cc: []
	}
	assert compose(hidden)!.bytestr().contains('To: undisclosed-recipients:;\r\n')
}

fn token_log_in(replies map[string]string) !(string, IError) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	received := chan string{cap: 1}
	port := int(listener.addr()!.port()!)
	spawn serve(mut listener, replies, received)
	mut client := new_smtp_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     port
		username: 'me@example.com'
	})
	client.conn = wire.open(client.config, network_timeout)!
	client.greet()!
	mut failure := IError(none)
	client.log_in_with_token('token') or { failure = err }
	client.conn.close()
	log := <-received
	return log, failure
}

fn test_token_log_in() {
	announced := '250-test\r\n250 AUTH LOGIN XOAUTH2'
	log, _ := token_log_in({
		'EHLO': announced
		'AUTH': '235 ok'
	})!
	sent := log.all_after('AUTH XOAUTH2 ').trim_space()
	assert base64.decode_str(sent) == 'user=me@example.com\x01auth=Bearer token\x01\x01'

	_, refused := token_log_in({
		'EHLO': announced
		'AUTH': '535 5.7.3 Authentication unsuccessful'
	})!
	assert refused is wire.TokenRefused
	assert refused.msg().contains('5.7.3')

	_, missing := token_log_in({
		'EHLO': '250 AUTH PLAIN'
	})!
	assert missing.msg().contains('OAuth2')
}

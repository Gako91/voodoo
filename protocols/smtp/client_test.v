module smtp

import net
import os
import time
import domain

// serve joue un serveur SMTP minimal pour une connexion et renvoie ce qu'il a reçu.
fn serve(mut listener net.TcpListener, received chan string) {
	mut conn := listener.accept() or {
		received <- 'accept: ${err}'
		return
	}
	conn.set_read_timeout(5 * time.second)
	mut log := ''
	mut in_data := false
	conn.write_string('220 test\r\n') or {}
	for {
		line := conn.read_line()
		if line == '' {
			break
		}
		log += line
		command := line.trim_space()
		if in_data {
			if command == '.' {
				in_data = false
				conn.write_string('250 ok\r\n') or {}
			}
			continue
		}
		if command == 'DATA' {
			in_data = true
			conn.write_string('354 go\r\n') or {}
		} else if command == 'QUIT' {
			conn.write_string('221 bye\r\n') or {}
			break
		} else {
			conn.write_string('250 ok\r\n') or {}
		}
	}
	conn.close() or {}
	received <- log
}

fn sample() domain.Email {
	return domain.Email{
		from:      domain.EmailAddress{'Équipe', 'moi@example.com'}
		to:        [domain.EmailAddress{'Dupont; Jean', 'a@example.com'},
			domain.EmailAddress{'', 'b@example.com'}]
		cc:        [domain.EmailAddress{'', 'c@example.com'}]
		bcc:       [domain.EmailAddress{'', 'cache@example.com'}]
		subject:   'Été'
		body_text: 'Bonjour'
		body_html: '<p>Bonjour</p>'
	}
}

fn test_send_delivers_to_everyone_and_hides_bcc() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_pj_${os.getpid()}.txt')
	os.write_file(path, 'contenu')!
	defer {
		os.rm(path) or {}
	}
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	listener.set_accept_timeout(5 * time.second)
	port := listener.addr()!.port()!
	received := chan string{cap: 1}
	spawn serve(mut listener, received)

	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: int(port) })
	mut email := sample()
	email.attachments = [domain.Attachment{ filename: 'été.txt', local_path: path }]
	client.send(email, '')!
	log := <-received
	listener.close()!

	for address in ['a', 'b', 'c', 'cache'] {
		assert log.contains('RCPT TO:<${address}@example.com>'), log
	}
	assert log.count('RCPT TO:') == 4
	message := log.all_after('DATA')
	assert !message.contains('cache@example.com')
	assert message.contains('Cc: <c@example.com>')
	assert message.contains('multipart/alternative')
	assert message.contains('filename="=?UTF-8?B?w6l0w6kudHh0?="')
	assert message.contains('Y29udGVudQ==')
	assert log.contains('QUIT')
}

fn test_password_is_refused_without_tls() {
	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: 1, username: 'moi' })
	client.send(sample(), 'secret') or {
		assert err.msg().contains('without TLS')
		return
	}
	assert false
}

fn test_invalid_messages_are_refused() {
	mut no_recipient := sample()
	no_recipient.to = []
	no_recipient.cc = []
	no_recipient.bcc = []
	mut injected := sample()
	injected.to = [domain.EmailAddress{'', 'a@example.com;intrus@example.com'}]
	mut missing_file := sample()
	missing_file.attachments = [domain.Attachment{ filename: 'x', local_path: '/inexistant/x' }]
	for email in [no_recipient, injected, missing_file] {
		if _ := build_mail(email) {
			assert false
		}
	}
}

fn test_file_without_text_and_slow_link() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_seul_${os.getpid()}.bin')
	os.write_file(path, 'x'.repeat(3 * 1024 * 1024))!
	defer {
		os.rm(path) or {}
	}
	mut email := sample()
	email.body_text = ''
	email.body_html = ''
	email.attachments = [domain.Attachment{ filename: 'seul.bin', local_path: path }]
	mail := build_mail(email)!
	assert mail.attachments.len == 1
	assert send_timeout(mail) == 94 * time.second
}

module smtp

import domain
import encoding.base64
import net
import os
import protocols.mime
import protocols.wire
import time

// serve joue un serveur SMTP pour une connexion et renvoie ce qu'il a reçu.
// `replies` remplace la réponse aux commandes qui commencent par sa clé.
fn serve(mut listener net.TcpListener, replies map[string]string, received chan string) {
	mut conn := listener.accept() or {
		received <- 'accept: ${err}'
		return
	}
	conn.set_read_timeout(5 * time.second)
	mut log := ''
	mut in_data := false
	conn.write_string('220-bienvenue\r\n220 test\r\n') or {}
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
			command = 'FIN'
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
		message_id: '<neuf@example.com>'
		from:       domain.EmailAddress{'Équipe', 'moi@example.com'}
		to:         [domain.EmailAddress{'Dupont; Jean', 'a@example.com'},
			domain.EmailAddress{'', 'b@example.com'}]
		cc:         [domain.EmailAddress{'', 'c@example.com'}]
		bcc:        [domain.EmailAddress{'', 'cache@example.com'},
			domain.EmailAddress{'', 'a@example.com'}]
		subject:    'Été'
		body_text:  'Bonjour'
		date:       time.now()
	}
}

// exchange envoie `message` au faux serveur ; renvoie l'échange et l'échec éventuel.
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
	log, failure := exchange('Subject: x\r\n\r\n.point\r\n..\r\nfin', {
		'EHLO': '250-test\r\n250 SIZE 1000'
	})!
	assert failure == ''
	for address in ['a', 'b', 'c', 'cache'] {
		assert log.contains('RCPT TO:<${address}@example.com>\r\n'), log
	}
	assert log.count('RCPT TO:') == 4
	assert log.contains('MAIL FROM:<moi@example.com> SIZE=29\r\n')
	assert log.ends_with('DATA\r\nSubject: x\r\n\r\n..point\r\n...\r\nfin\r\n.\r\nQUIT\r\n')
}

fn test_refusals_are_explained() {
	mut log, mut failure := exchange('x', {
		'RCPT TO:<c@': '550-inconnu\r\n550 ici'
	})!
	assert failure.contains('c@example.com') && failure.contains('550 inconnu ici')
	assert !log.contains('DATA'), 'rien ne part si un destinataire est refusé'
	log, failure = exchange('x', {
		'FIN': '554 indésirable'
	})!
	assert failure == 'message refusé : 554 indésirable'
	log, failure = exchange('x', {
		'FIN': ''
	})!
	assert failure.contains('peut-être parti')
	log, failure = exchange('x', {
		'QUIT': ''
	})!
	assert failure == '', 'le message était accepté'
	log, failure = exchange('x', {
		'EHLO': 'n’importe quoi'
	})!
	assert failure == 'réponse SMTP incomprise'
}

fn test_password_is_refused_without_tls() {
	mut client := new_smtp_client(domain.ServerConfig{ host: '127.0.0.1', port: 1, username: 'moi' })
	client.send(sample(), [], 'secret') or {
		assert err.msg().contains('chiffrée')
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
	for address in ['a@example.com;intrus@example.com', 'a@b\r\nDATA', 'a@b> SIZE=1', 'é@example.com',
		'personne'] {
		mut injected := sample()
		injected.bcc = [domain.EmailAddress{'', address}]
		emails << injected
	}
	for email in emails {
		client.send(email, [], '') or {
			assert err.msg().contains('invalide') || err.msg().contains('aucun destinataire')
				|| err.msg().contains('accentuée')
			continue
		}
		assert false
	}
}

fn test_compose() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_message_${os.getpid()}.txt')
	os.write_file(path, 'contenu')!
	defer {
		os.rm(path) or {}
	}
	mut email := sample()
	email.subject = 'Été\r\nX-Intrus: 1'
	email.in_reply_to = '<parent@example.com>'
	email.references = ['<racine@example.com>', '<x@y>\r\nX-Intrus: 2', '<parent@example.com>']
	email.attachments = [domain.Attachment{ filename: 'été.txt', local_path: path }]
	message := compose(email)!
	text := message.bytestr()
	headers := text.all_before('\r\n\r\n')
	assert headers.contains('To: "Dupont; Jean" <a@example.com>,\r\n b@example.com\r\n')
	assert headers.contains('Cc: c@example.com\r\n')
	assert headers.contains('\r\nMessage-ID: <neuf@example.com>\r\n')
	assert headers.contains('\r\nIn-Reply-To: <parent@example.com>\r\nReferences: <racine@example.com>\r\n <parent@example.com>\r\n')
	assert !headers.contains('\r\nX-Intrus')
	assert mime.decode_header(headers.all_after('Subject: ').all_before('\r\nMIME')) == 'Été  X-Intrus: 1'
	assert text.contains('\r\nQm9uam91cg==\r\n')
	assert text.contains('\r\n' + base64.encode_str('contenu') + '\r\n')
	assert message.all(it < 128)
	assert !text.replace('\r\n', '').contains_any('\r\n')

	// Le Cci n'apparaît que dans la copie de l'expéditeur.
	assert !text.contains('cache@example.com')
	assert sent_copy(email, message)!.bytestr() == 'Bcc: cache@example.com,\r\n a@example.com\r\n' + text

	email.attachments[0].local_path = '/inexistant/x'
	if _ := compose(email) {
		assert false
	}
	email.attachments = []
	email.body_html = '<p>x</p>'
	if _ := compose(email) {
		assert false, 'le HTML ne doit pas être perdu en silence'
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
		username: 'moi@example.com'
	})
	client.conn = wire.open(client.config, network_timeout)!
	client.greet()!
	mut failure := IError(none)
	client.log_in_with_token('jeton') or { failure = err }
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
	assert base64.decode_str(sent) == 'user=moi@example.com\x01auth=Bearer jeton\x01\x01'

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

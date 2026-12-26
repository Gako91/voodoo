module imap

import domain
import encoding.base64
import net
import net.imap as netimap

const plain_text = 'Bonjour Zo=C3=A9,\r\n=C3=A0 demain.'
const html_text = '<p>Un <b>texte</b> en HTML</p>'

fn literal(text string) string {
	return '{${text.len}}\r\n${text}'
}

fn envelope(subject string) string {
	return 'ENVELOPE ("Fri, 25 Dec 2026 10:00:00 +0000" "${subject}" (("=?UTF-8?Q?Ren=C3=A9e?=" NIL "renee" "example.com")) NIL ((NIL NIL "liste" "example.com")) ((NIL NIL "moi" "example.com")) NIL NIL NIL "<m@example.com>")'
}

// serve joue un serveur minimal et renvoie les commandes reçues.
fn serve(mut listener net.TcpListener, commands chan string) {
	mut conn := listener.accept() or { return }
	conn.write_string('* OK [CAPABILITY IMAP4rev1] pret\r\n') or { return }
	for {
		line := conn.read_line().trim_space()
		if line == '' {
			return
		}
		tag := line.all_before(' ')
		command := line.all_after(' ')
		commands <- command
		mut out := ''
		if command.starts_with('CAPABILITY') {
			out = '* CAPABILITY IMAP4rev1\r\n'
		} else if command.starts_with('LIST') {
			out = '* LIST () "." "INBOX"\r\n* LIST (\\Noselect) "." "Vide"\r\n' +
				'* LIST (\\Sent) "." "INBOX.Partis"\r\n* LIST () "." "Corbeille"\r\n' +
				'* LIST () "." "Projets.&AMk-t&AOk-"\r\n'
		} else if command.starts_with('EXAMINE') {
			out = '* 3 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
		} else if command.starts_with('SELECT') {
			out = '* 3 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
			if command.contains('Partage') {
				conn.write_string('${out}${tag} OK [READ-ONLY] fini\r\n') or { return }
				continue
			}
		} else if command.starts_with('UID FETCH') && command.contains('ENVELOPE') {
			out =
				'* 2 FETCH (UID 20 FLAGS () INTERNALDATE "25-Dec-2026 10:00:01 +0000" ${envelope('=?ISO-8859-1?Q?=C9t=E9?=')} BODYSTRUCTURE (("TEXT" "PLAIN" ("CHARSET" "UTF-8") NIL NIL "QUOTED-PRINTABLE" ${plain_text.len} 2)("APPLICATION" "PDF" ("NAME" "plan.pdf") NIL NIL "BASE64" 4000) "MIXED"))\r\n' +
					'* 3 FETCH (UID 30 FLAGS (\\Seen \\Flagged) INTERNALDATE "25-Dec-2026 10:00:02 +0000" ${envelope('Lettre')} BODYSTRUCTURE ("TEXT" "HTML" ("CHARSET" "UTF-8") NIL NIL "7BIT" ${html_text.len} 1))\r\n'
		} else if command.starts_with('UID FETCH') && command.contains('(UID FLAGS)') {
			out = '* 1 FETCH (UID 10 FLAGS (\\Seen))\r\n'
		} else if command.starts_with('UID FETCH') {
			if command.contains('20') {
				out += '* 2 FETCH (UID 20 BODY[1]<0> ${literal(plain_text)})\r\n'
			}
			if command.contains('30') {
				out += '* 3 FETCH (UID 30 BODY[1]<0> ${literal(html_text)})\r\n'
			}
		} else if command.starts_with('FETCH 1 ') || command.starts_with('FETCH 1:1 ') {
			out = '* 1 FETCH (UID 10 FLAGS (\\Seen))\r\n'
		} else if command.starts_with('FETCH 2:3') {
			out = '* 2 FETCH (UID 20 FLAGS ())\r\n* 3 FETCH (UID 30 FLAGS ())\r\n'
		} else if command.starts_with('FETCH') {
			out = '* 1 FETCH (UID 10 FLAGS (\\Seen))\r\n* 2 FETCH (UID 20 FLAGS ())\r\n* 3 FETCH (UID 30 FLAGS (\\Seen \\Flagged))\r\n'
		} else if command.starts_with('APPEND') {
			conn.write_string('+ pret\r\n') or { return }
			size := command.all_after_last('{').int()
			mut body := ''
			for body.len < size {
				body += conn.read_line()
			}
			// Ligne vide qui termine la commande.
			if body.len == size {
				conn.read_line()
			}
			commands <- 'MESSAGE ' + body[..size]
		} else if command.starts_with('LOGOUT') {
			conn.write_string('* BYE\r\n${tag} OK\r\n') or {}
			conn.close() or {}
			return
		}
		conn.write_string('${out}${tag} OK fini\r\n') or { return }
	}
}

fn test_reads_folders_and_messages_without_changing_them() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	commands := chan string{cap: 50}
	server := spawn serve(mut listener, commands)

	mut client := new_imap_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     int(port)
		security: .none
	})
	client.connect('')!
	folders := client.fetch_folders('acc')!
	assert folders.map(it.name) == ['INBOX', 'Partis', 'Corbeille', 'Projets / Été']
	assert folders.map(it.folder_type) == [domain.FolderType.inbox, .sent, .trash, .custom]

	update := client.fetch_mailbox(folders[0], domain.KnownMailbox{ uid_validity: 7, uids: [u32(10)] },
		50, 0)!
	client.disconnect()
	server.wait()
	listener.close()!

	assert update.uid_validity == 7
	assert update.flags.map(it.uid) == [u32(10), 20, 30]
	assert update.emails.map(it.uid) == [u32(20), 30], 'le message connu n est pas relu'
	first := update.emails[0]
	assert first.subject == 'Été'
	assert first.from.name == 'Renée'
	assert first.reply_to[0].address == 'liste@example.com'
	assert first.to[0].address == 'moi@example.com'
	assert first.body_text == 'Bonjour Zoé,\r\nà demain.' || first.body_text == 'Bonjour Zoé,\nà demain.'
	assert first.attachments.map(it.filename) == ['plan.pdf']
	assert first.attachments[0].size_bytes == 3000
	assert !first.is_read
	assert update.emails[1].body_text == 'Un texte en HTML'
	assert update.emails[1].is_flagged

	commands.close()
	for {
		command := <-commands or { break }
		assert !command.starts_with('SELECT') && !command.contains('STORE')
			&& !command.contains('EXPUNGE'), command
		assert !command.contains('BODY['), command
	}
}

fn test_older_known_messages_are_checked_too() {
	for known, expected in {
		// 4 et 10 sont connus : leur état est relu, et 4 a disparu.
		'4,10,30': 'UID FETCH 20 '
		// 10 est arrivé entre deux réceptions, avant les deux derniers.
		'4,30':    'UID FETCH 10,20 '
	} {
		mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
		port := listener.addr()!.port()!
		commands := chan string{cap: 50}
		server := spawn serve(mut listener, commands)
		mut client := new_imap_client(domain.ServerConfig{
			host:     '127.0.0.1'
			port:     int(port)
			security: .none
		})
		client.connect('')!
		update := client.fetch_mailbox(domain.Folder{ id: 'acc/INBOX', remote_path: 'INBOX' },
			domain.KnownMailbox{ uid_validity: 7, uids: known.split(',').map(it.u32()) }, 2, 0)!
		client.disconnect()
		server.wait()
		listener.close()!
		commands.close()
		mut seen := []string{}
		for {
			seen << <-commands or { break }
		}
		assert update.first_uid == 4
		assert update.flags.map(it.uid) == [u32(20), 30, 10]
		assert update.flags[2].is_read
		assert seen.any(it.starts_with('UID FETCH 4:19 (UID FLAGS)')), seen.str()
		assert seen.any(it.starts_with(expected) && it.contains('ENVELOPE')), seen.str()
	}
}

fn test_older_messages_are_read_on_request() {
	for older in [0, 5] {
		mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
		port := listener.addr()!.port()!
		commands := chan string{cap: 50}
		server := spawn serve(mut listener, commands)
		mut client := new_imap_client(domain.ServerConfig{
			host:     '127.0.0.1'
			port:     int(port)
			security: .none
		})
		client.connect('')!
		update := client.fetch_mailbox(domain.Folder{ id: 'acc/INBOX', remote_path: 'INBOX' },
			domain.KnownMailbox{ uid_validity: 7, uids: [u32(20), 30] }, 2, older)!
		client.disconnect()
		server.wait()
		listener.close()!
		commands.close()
		mut seen := []string{}
		for {
			seen << <-commands or { break }
		}
		asked := seen.any(it.starts_with('UID FETCH 10 ') && it.contains('ENVELOPE'))
		if older == 0 {
			assert update.has_older
			assert update.first_uid == 20
			assert !asked
		} else {
			assert !update.has_older, 'le début du dossier est atteint'
			assert update.first_uid == 10
			assert asked, seen.str()
		}
	}
}

fn test_many_new_messages_are_read_in_batches() {
	assert batches([]).len == 0
	parts := batches([]u32{len: 230, init: u32(index + 1)})
	assert parts.map(it.len) == [50, 50, 50, 50]
	assert parts[0][0] == 230, 'les plus récents d abord'
	assert parts[3].last() == 31
}

fn test_mark_read_only_adds_the_seen_flag() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	commands := chan string{cap: 50}
	server := spawn serve(mut listener, commands)
	mut client := new_imap_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     int(port)
		security: .none
	})
	client.connect('')!
	folder := domain.Folder{
		remote_path:  'INBOX'
		uid_validity: 7
	}
	client.mark_read(folder: folder, uids: [u32(20), 30])!
	mut refused := []string{}
	client.mark_read(folder: domain.Folder{ ...folder, uid_validity: 8 }, uids: [u32(20)]) or {
		refused << 'renuméroté'
	}
	client.mark_read(folder: domain.Folder{ ...folder, remote_path: 'Partage' }, uids: [u32(20)]) or {
		refused << 'lecture seule'
	}
	client.disconnect()
	server.wait()
	listener.close()!
	assert refused == ['renuméroté', 'lecture seule']

	commands.close()
	mut writes := []string{}
	for {
		command := <-commands or { break }
		if command.contains('STORE') || command.contains('EXPUNGE') || command.starts_with('CLOSE') {
			writes << command
		}
	}
	assert writes == ['UID STORE 20,30 +FLAGS.SILENT (\\Seen)']
}

fn test_save_sent_adds_a_read_message_to_the_sent_folder() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	commands := chan string{cap: 50}
	server := spawn serve(mut listener, commands)
	mut client := new_imap_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     int(port)
		security: .none
	})
	client.connect('')!
	message := 'Subject: a\r\n\r\nBonjour\r\n'
	client.save_sent(message.bytes())!
	client.disconnect()
	server.wait()
	listener.close()!

	commands.close()
	mut seen := []string{}
	for {
		seen << <-commands or { break }
	}
	assert 'APPEND "INBOX.Partis" (\\Seen) {${message.len}}' in seen, seen.str()
	assert 'MESSAGE ${message}' in seen
}

// move_commands déplace un message sur un serveur doté de `capabilities` et
// renvoie les commandes qui modifient la boîte.
fn move_commands(capabilities string, request domain.MoveRequest) !([]string, string) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	commands := chan string{cap: 50}
	server := spawn fn [capabilities, commands] (mut listener net.TcpListener) {
		mut conn := listener.accept() or { return }
		conn.write_string('* OK pret\r\n') or { return }
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				return
			}
			tag := line.all_before(' ')
			command := line.all_after(' ')
			mut out := ''
			if command == 'CAPABILITY' {
				out = '* CAPABILITY IMAP4rev1 ${capabilities}\r\n'
			} else if command.starts_with('SELECT') {
				out = '* 3 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
			} else if command != 'LOGOUT' {
				commands <- command
			}
			conn.write_string('${out}${tag} OK fini\r\n') or { return }
		}
	}(mut listener)
	mut client := new_imap_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     int(port)
		security: .none
	})
	client.connect('')!
	mut failure := ''
	client.move_message(request) or { failure = err.msg() }
	client.disconnect()
	server.wait()
	listener.close()!
	commands.close()
	mut seen := []string{}
	for {
		seen << <-commands or { break }
	}
	return seen, failure
}

fn test_move_and_delete_touch_only_one_message() {
	forever := domain.MoveRequest{
		folder:  domain.Folder{
			remote_path:  'INBOX'
			uid_validity: 7
		}
		uid:     20
		is_read: true
	}
	to_trash := domain.MoveRequest{
		...forever
		target: domain.Folder{
			remote_path: 'Trash'
		}
	}
	seen := 'UID STORE 20 +FLAGS.SILENT (\\Seen)'
	deleted := 'UID STORE 20 +FLAGS.SILENT (\\Deleted)'

	mut commands, mut failure := move_commands('MOVE UIDPLUS', to_trash)!
	assert commands == [seen, 'UID MOVE 20 "Trash"']
	assert failure == ''

	commands, failure = move_commands('UIDPLUS', to_trash)!
	assert commands == [seen, 'UID COPY 20 "Trash"', deleted, 'UID EXPUNGE 20']
	assert failure == ''

	commands, failure = move_commands('UIDPLUS', forever)!
	assert commands == [deleted, 'UID EXPUNGE 20']
	assert failure == ''

	// Rien n'est modifié si le serveur ne sait pas viser un seul message, ou si
	// le dossier a été renuméroté.
	renumbered := domain.MoveRequest{
		...to_trash
		folder: domain.Folder{
			remote_path:  'INBOX'
			uid_validity: 8
		}
	}
	for request in [to_trash, forever, renumbered] {
		commands, failure = move_commands('', request)!
		assert commands == []
		assert failure != ''
	}
}

fn test_downloads_attachment_in_chunks() {
	// Plus d'un morceau, dont la coupure tombe au milieu d'un groupe base64.
	content := []u8{len: 700_001, init: u8(index * 7)}
	encoded := base64.encode(content)
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	server := spawn fn [encoded] (mut listener net.TcpListener) {
		mut conn := listener.accept() or { return }
		conn.write_string('* OK [CAPABILITY IMAP4rev1] pret\r\n') or { return }
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				return
			}
			tag := line.all_before(' ')
			mut out := ''
			if line.contains('CAPABILITY') {
				out = '* CAPABILITY IMAP4rev1\r\n'
			} else if line.contains('EXAMINE') {
				out = '* 1 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
			} else if line.contains('BODYSTRUCTURE') {
				out = '* 1 FETCH (UID 20 BODYSTRUCTURE (("TEXT" "PLAIN" NIL NIL NIL "7BIT" 2 1)("APPLICATION" "PDF" NIL NIL NIL "BASE64" ${encoded.len}) "MIXED"))\r\n'
			} else if line.contains('2.MIME') {
				out = '* 1 FETCH (UID 20 BODY[2.MIME] ${literal("Content-Disposition: attachment;\r\n filename*=UTF-8''%C3%A9t%C3%A9.pdf\r\n\r\n")})\r\n'
			} else if line.contains('BODY.PEEK[2]') {
				offset := line.all_after('<').int()
				end := if offset + chunk_bytes < encoded.len {
					offset + chunk_bytes
				} else {
					encoded.len
				}
				out = '* 1 FETCH (UID 20 BODY[2]<${offset}> ${literal(encoded[offset..end])})\r\n'
			}
			conn.write_string('${out}${tag} OK fini\r\n') or { return }
		}
	}(mut listener)

	mut client := new_imap_client(domain.ServerConfig{
		host:     '127.0.0.1'
		port:     int(port)
		security: .none
	})
	client.connect('')!
	folder := domain.Folder{
		remote_path:  'INBOX'
		uid_validity: 7
	}
	file := domain.Attachment{
		id:       '2'
		filename: 'application/pdf'
	}
	received := chan []u8{cap: 20}
	name := client.fetch_attachment(folder, 20, file, fn [received] (data []u8) ! {
		received <- data
	})!
	received.close()
	mut bytes := []u8{}
	for {
		bytes << <-received or { break }
	}
	assert name == 'été.pdf'
	assert bytes == content

	if _ := client.fetch_attachment(domain.Folder{ ...folder, uid_validity: 8 }, 20, file, fn (_ []u8) ! {}) {
		assert false, 'un dossier renuméroté doit être refusé'
	}
	client.disconnect()
	server.wait()
	listener.close()!
}

fn test_structure_of_nested_message() {
	text := netimap.BodyStructure{ media_type: 'TEXT', media_subtype: 'PLAIN', size: 10 }
	html := netimap.BodyStructure{ media_type: 'TEXT', media_subtype: 'HTML', size: 10 }
	content := inspect(netimap.BodyStructure{
		parts: [netimap.BodyStructure{ parts: [html, text] },
			netimap.BodyStructure{ media_type: 'IMAGE', media_subtype: 'PNG' }]
	})
	part := content.text or { panic('texte attendu') }
	assert part.section == '1.2'
	assert content.attachments.len == 0
}

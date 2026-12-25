module imap

import domain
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
		} else if command.starts_with('UID FETCH') && command.contains('ENVELOPE') {
			out =
				'* 2 FETCH (UID 20 FLAGS () INTERNALDATE "25-Dec-2026 10:00:01 +0000" ${envelope('=?ISO-8859-1?Q?=C9t=E9?=')} BODYSTRUCTURE (("TEXT" "PLAIN" ("CHARSET" "UTF-8") NIL NIL "QUOTED-PRINTABLE" ${plain_text.len} 2)("APPLICATION" "PDF" ("NAME" "plan.pdf") NIL NIL "BASE64" 4000) "MIXED"))\r\n' +
					'* 3 FETCH (UID 30 FLAGS (\\Seen \\Flagged) INTERNALDATE "25-Dec-2026 10:00:02 +0000" ${envelope('Lettre')} BODYSTRUCTURE ("TEXT" "HTML" ("CHARSET" "UTF-8") NIL NIL "7BIT" ${html_text.len} 1))\r\n'
		} else if command.starts_with('UID FETCH') {
			if command.contains('20') {
				out += '* 2 FETCH (UID 20 BODY[1]<0> ${literal(plain_text)})\r\n'
			}
			if command.contains('30') {
				out += '* 3 FETCH (UID 30 BODY[1]<0> ${literal(html_text)})\r\n'
			}
		} else if command.starts_with('FETCH') {
			out = '* 1 FETCH (UID 10 FLAGS (\\Seen))\r\n* 2 FETCH (UID 20 FLAGS ())\r\n* 3 FETCH (UID 30 FLAGS (\\Seen \\Flagged))\r\n'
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
		50)!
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

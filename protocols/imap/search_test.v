module imap

import domain
import net
import protocols.netimap

fn test_criteria() {
	assert ascii_search(['a"b\\c']) == 'OR OR OR OR SUBJECT "a\\"b\\\\c" FROM "a\\"b\\\\c" TO "a\\"b\\\\c" CC "a\\"b\\\\c" BODY "a\\"b\\\\c"'
	approximate := ascii_search(['Réunion'])
	assert approximate.contains('SUBJECT "reunion"') && approximate.contains('SUBJECT "union"')
	assert approximate.count('OR ') == 9
	assert ascii_search(['日本']) == ''
	text, literals := exact_search(['quote', 'été', 'août'])
	assert literals.map(it.bytestr()) == ['été', 'août']
	assert text.len == 3 && text[0].starts_with('CHARSET UTF-8 OR ') && text[0].ends_with(' TEXT ')
	assert text[1] == ' TEXT ' && text[2] == ''
	assert domain.search_words(' quote\r\nA1  LOGOUT - quote ') == ['quote', 'A1', 'LOGOUT']
}

// search_server knows messages 1 to 5 and always finds 1, 3, 4 and 5.
fn search_server(mut listener net.TcpListener, refuses_utf8 bool, commands chan string) {
	mut conn := listener.accept() or { return }
	conn.write_string('* OK ready\r\n') or {}
	for {
		line := conn.read_line().trim_space()
		if line == '' {
			return
		}
		tag := line.all_before(' ')
		command := line.all_after_first(' ')
		commands <- command
		mut out := ''
		if command.starts_with('EXAMINE') {
			out = '* 5 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
		} else if command.starts_with('UID SEARCH CHARSET') {
			if refuses_utf8 {
				conn.write_string('${tag} NO [BADCHARSET (US-ASCII)] refused\r\n') or {}
				continue
			}
			conn.write_string('+ continue\r\n') or {}
			commands <- conn.read_line().trim_space()
			out = '* SEARCH 1 3 4 5\r\n'
		} else if command.starts_with('UID SEARCH') {
			out = '* SEARCH 1 3 4 5\r\n'
		} else if command.contains('FLAGS)') {
			out = '* 2 FETCH (UID 2 FLAGS (\\Seen))\r\n'
		} else if command.contains('ENVELOPE') {
			asked := netimap.parse_seq_set(command.all_after('UID FETCH ').all_before(' ')) or { return }
			for uid in asked.numbers() or { return } {
				out += '* ${uid} FETCH (UID ${uid} FLAGS () ENVELOPE (NIL "Subject ${uid}" NIL NIL NIL NIL NIL NIL NIL "<${uid}@x>"))\r\n'
			}
		}
		conn.write_string('${out}${tag} OK done\r\n') or {}
	}
}

fn found(folder domain.Folder, query domain.MailQuery, known domain.KnownMailbox, limit int, refuses_utf8 bool) !(domain.FoundMailbox, []string) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	commands := chan string{cap: 50}
	port := int(listener.addr()!.port()!)
	spawn search_server(mut listener, refuses_utf8, commands)
	mut client := new_imap_client(domain.ServerConfig{ host: '127.0.0.1', port: port })
	client.connect('')!
	result := client.search_mailbox(folder, query, known, limit, {
		'<5@x>': true
	})!
	mut seen := []string{}
	for commands.len > 0 {
		seen << <-commands
	}
	return result, seen
}

const inbox = domain.Folder{
	id:          'acc/INBOX'
	remote_path: 'INBOX'
}

fn test_only_unknown_results_are_read() {
	known := domain.KnownMailbox{
		uid_validity: 7
		uids:         [u32(5)]
		apart:        [u32(1), 2]
	}
	result, commands := found(inbox, domain.MailQuery{ words: ['quote'] }, known, 1, false)!
	assert result.emails.map(it.uid) == [u32(4)], 'the most recent of the unknown ones'
	assert result.has_more, 'message 3 is still to be read'
	assert result.matches == [u32(5), 4, 1]
	assert result.checked == [u32(1), 2]
	assert result.flags.map(it.uid) == [u32(2)], 'message 1 is gone from the server'
	assert commands.any(it == 'UID FETCH 1:2 (UID FLAGS)'), commands.str()
	assert !commands.any(it.contains('STORE') || it.starts_with('SELECT'))

	renumbered, _ := found(inbox, domain.MailQuery{ words: ['quote'] }, domain.KnownMailbox{ ...known, uid_validity: 6 }, 10,
		false)!
	assert renumbered.emails.len == 4
	assert renumbered.checked == []
}

fn test_unread_messages_are_listed() {
	known := domain.KnownMailbox{
		uid_validity: 7
		uids:         [u32(5)]
		apart:        [u32(2)]
	}
	result, commands := found(inbox, domain.MailQuery{ is_unread: true }, known, 2, false)!
	assert 'UID SEARCH UNSEEN' in commands
	assert result.emails.map(it.uid).sorted() == [u32(3), 4]
	assert result.has_more, 'message 1 is still to be read'
	assert result.checked.sorted() == [u32(2), 5], 'a message already received may have been read elsewhere'
	assert !commands.any(it.contains('STORE') || it.starts_with('SELECT'))
}

fn test_accents() {
	exact, sent := found(inbox, domain.MailQuery{ words: ['été'] }, domain.KnownMailbox{}, 10, false)!
	assert 'été' in sent
	assert exact.matches.len == 4
	refused, retried := found(inbox, domain.MailQuery{ words: ['réunion'] }, domain.KnownMailbox{}, 10, true)!
	assert retried.any(it.starts_with('UID SEARCH OR') && it.contains('"reunion"')), retried.str()
	assert refused.emails.len == 4
	assert refused.matches == [], 'an approximate search proves nothing'
}

fn test_copies_are_skipped() {
	all := domain.Folder{
		...inbox
		holds_all: true
	}
	result, _ := found(all, domain.MailQuery{ words: ['quote'] }, domain.KnownMailbox{}, 2, false)!
	mut uids := result.emails.map(it.uid)
	uids.sort()
	assert uids == [u32(3), 4], 'message 5 is already in another folder'
	assert result.has_more
}

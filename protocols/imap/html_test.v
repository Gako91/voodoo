module imap

import domain
import encoding.base64
import net
import time

const layout = '<p>Été <img src="cid:logo@x"><img src="cid:logo%40x"><img src="cid:logo@x2"><img src="cid:missing"></p>'
const layout_structure = '((("TEXT" "PLAIN" ("CHARSET" "UTF-8") NIL NIL "7BIT" 10 1)("TEXT" "HTML" ("CHARSET" "UTF-8") NIL NIL "BASE64" 200 3) "ALTERNATIVE")("IMAGE" "PNG" NIL "<logo@x>" NIL "BASE64" 8)("IMAGE" "GIF" ("NAME" "b.gif") "<logo@x2>" NIL "BASE64" 8)("IMAGE" "SVG+XML" NIL "<missing>" NIL "BASE64" 8) "RELATED")'

fn serve_layout(mut listener net.TcpListener, commands chan string) {
	mut conn := listener.accept() or { return }
	conn.set_read_timeout(5 * time.second)
	conn.write_string('* OK ready\r\n') or {}
	for {
		line := conn.read_line().trim_space()
		if line == '' {
			break
		}
		command := line.all_after(' ')
		commands <- command
		mut out := ''
		if command.starts_with('EXAMINE') {
			out = '* 1 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n'
		} else if command.contains('BODYSTRUCTURE') {
			body := if command.contains('FETCH 5 ') {
				layout_structure
			} else {
				'("TEXT" "PLAIN" NIL NIL NIL "7BIT" 10 1)'
			}
			out = '* 1 FETCH (UID ${command.all_after('FETCH ').int()} BODYSTRUCTURE ${body})\r\n'
		} else if command.contains('BODY.PEEK') {
			section := command.all_after('PEEK[').all_before(']')
			content := match section {
				'1.2' { base64.encode_str(layout) }
				'2' { 'QUJD\r\n' }
				'3' { 'REVG' }
				else { 'unexpected' }
			}
			origin := if section == '1.2' { '<0>' } else { '' }
			out = '* 1 FETCH (UID 5 BODY[${section}]${origin} {${content.len}}\r\n${content})\r\n'
		}
		conn.write_string('${out}${line.all_before(' ')} OK done\r\n') or {}
	}
	conn.close() or {}
}

fn test_layout_carries_its_images() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	listener.set_accept_timeout(5 * time.second)
	port := int(listener.addr()!.port()!)
	commands := chan string{cap: 50}
	server := spawn serve_layout(mut listener, commands)
	mut client := new_imap_client(domain.ServerConfig{ host: '127.0.0.1', port: port })
	client.connect('')!
	folder := domain.Folder{
		remote_path:  'INBOX'
		uid_validity: 7
	}
	html := client.fetch_html(folder, 5)!
	assert html == '<p>Été <img src="data:image/png;base64,QUJD"><img src="data:image/png;base64,QUJD"><img src="data:image/gif;base64,REVG"><img src="cid:missing"></p>'
	assert client.fetch_html(folder, 6)! == ''
	if _ := client.fetch_html(domain.Folder{ ...folder, uid_validity: 8 }, 5) {
		assert false, 'the old UIDs no longer refer to anything'
	}
	client.disconnect()
	server.wait()
	commands.close()
	for {
		command := <-commands or { break }
		assert !command.starts_with('SELECT') && !command.contains('BODY['), 'message not marked as read'
	}
}

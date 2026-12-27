module caldav

import net
import time

const event_file = 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:e1\nSUMMARY:Café &amp; thé\nDTSTART:20261224T100000\nEND:VEVENT\nEND:VCALENDAR'

fn multistatus(responses string) string {
	return '<?xml version="1.0"?><x:multistatus xmlns:x="DAV:" xmlns:cal="urn:ietf:params:xml:ns:caldav">${responses}</x:multistatus>'
}

fn found(href string, props string) string {
	return '<x:response><x:href>${href}</x:href><x:propstat><x:prop>${props}</x:prop><x:status>HTTP/1.1 200 OK</x:status></x:propstat><x:propstat><x:prop><x:displayname>refusé</x:displayname></x:prop><x:status>HTTP/1.1 404 Not Found</x:status></x:propstat></x:response>'
}

// serve joue un serveur qui répond selon la méthode et le chemin.
fn serve(mut listener net.TcpListener, seen chan string, location string) {
	for {
		mut conn := listener.accept() or { return }
		conn.set_read_timeout(5 * time.second)
		request := conn.read_line().trim_space()
		mut length := 0
		mut authorized := false
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				break
			}
			if line.to_lower().starts_with('content-length:') {
				length = line.all_after(':').trim_space().int()
			}
			authorized = authorized || line.contains('Basic bW9pOnNlY3JldA==')
		}
		mut body := []u8{len: length}
		mut got := 0
		for got < length {
			got += conn.read(mut body[got..]) or { break }
		}
		what := request.all_before_last(' ')
		seen <- what
		status, header, answer := if !authorized {
			'401 Unauthorized', '', ''
		} else if what == 'PROPFIND /.well-known/caldav' {
			'301 Moved Permanently', 'Location: ${location}\r\n', ''
		} else if what == 'PROPFIND /dav/' {
			'207 Multi-Status', '', multistatus(found('/dav/',
				'<x:current-user-principal><x:href>/moi/</x:href></x:current-user-principal>'))
		} else if what == 'PROPFIND /moi/' {
			'207 Multi-Status', '', multistatus(found('/moi/',
				'<cal:calendar-home-set><x:href>/agendas/</x:href></cal:calendar-home-set>'))
		} else if what == 'PROPFIND /agendas/' {
			'207 Multi-Status', '', multistatus(found('/agendas/', '<x:resourcetype><x:collection/></x:resourcetype>') +
				found('/agendas/taches/', '<x:resourcetype><cal:calendar/></x:resourcetype><cal:supported-calendar-component-set><cal:comp name="VTODO"/></cal:supported-calendar-component-set>') +
				found('perso%20bis/', '<x:resourcetype><x:collection/><cal:calendar/></x:resourcetype><x:displayname>Perso</x:displayname><calendar-color>#E67C73FF</calendar-color><getctag>v1</getctag><x:current-user-privilege-set><x:privilege><x:read/></x:privilege></x:current-user-privilege-set>') +
				found('/agendas/piege/', '<x:resourcetype><cal:calendar/></x:resourcetype><calendar-color>#fff;}&lt;b&gt;</calendar-color>'))
		} else if what.starts_with('REPORT') {
			'207 Multi-Status', '', multistatus(found('/agendas/e1.ics',
				'<cal:calendar-data>${event_file}</cal:calendar-data>'))
		} else {
			'404 Not Found', '', ''
		}
		conn.write_string('HTTP/1.1 ${status}\r\n${header}Content-Length: ${answer.len}\r\nConnection: close\r\n\r\n${answer}') or {}
		conn.close() or {}
	}
}

fn drain(seen chan string) []string {
	mut out := []string{}
	for {
		select {
			what := <-seen {
				out << what
			}
			else {
				break
			}
		}
	}
	return out
}

fn test_discovery_and_reading() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	seen := chan string{cap: 50}
	spawn serve(mut listener, seen, '/dav/')
	client := new_caldav_client('http://127.0.0.1:${port}', 'moi', 'secret')
	calendars := client.fetch_calendars('acc')!
	assert drain(seen) == ['PROPFIND /.well-known/caldav', 'PROPFIND /dav/', 'PROPFIND /moi/',
		'PROPFIND /agendas/']
	assert calendars.map(it.name) == ['Perso', 'piege'], 'les listes de tâches sont ignorées'
	assert calendars[0].color == '#e67c73'
	assert calendars[0].version == 'v1'
	assert !calendars[0].can_edit && calendars[1].can_edit, 'droits annoncés, ou supposés'
	assert calendars[0].caldav_url == 'http://127.0.0.1:${port}/agendas/perso%20bis/'
	assert calendars[1].color == '', 'une couleur douteuse est écartée'

	reading := client.fetch_events(calendars[0], time.new(year: 2026, month: 1, day: 1), time.new(
		year:  2027
		month: 1
		day:   1
	))!
	assert reading.events.map(it.title) == ['Café & thé']
	assert reading.events[0].calendar_id == calendars[0].id
	assert reading.events[0].href == '/agendas/e1.ics'
	assert drain(seen).all(it.starts_with('REPORT'))

	// Un mot de passe refusé n'est essayé qu'une fois.
	refused := new_caldav_client('http://127.0.0.1:${port}', 'moi', 'faux')
	if _ := refused.fetch_calendars('acc') {
		assert false
	} else {
		assert err.msg().contains('mot de passe')
	}
	assert drain(seen).len == 1
	// L'écoute reste ouverte : fermée, son numéro irait au serveur du test suivant
	// et celui-ci répondrait à sa place.
}

fn test_password_never_leaves_an_encrypted_connection() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	seen := chan string{cap: 50}
	spawn serve(mut listener, seen, 'http://example.com/dav/')
	for url in ['http://127.0.0.1:${port}', 'http://example.com/', 'ftp://127.0.0.1/'] {
		if _ := new_caldav_client(url, 'moi', 'secret').fetch_calendars('acc') {
			assert false
		} else {
			assert err.msg().contains('https://'), err.msg()
		}
	}
	listener.close()!
}

fn test_token_stays_with_its_server() {
	client := new_token_client('https://agenda.example.com/caldav/', 'jeton')
	assert client.authorization() == 'Bearer jeton'
	client.check_destination('https://agenda.example.com/ailleurs/')!
	for url in ['https://example.com/', 'http://agenda.example.com/'] {
		client.check_destination(url) or { continue }
		assert false, url
	}
}

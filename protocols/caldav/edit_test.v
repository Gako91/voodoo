module caldav

import domain
import net
import time

fn reply(responses string) string {
	return '<?xml version="1.0"?><x:multistatus xmlns:x="DAV:" xmlns:cal="urn:ietf:params:xml:ns:caldav">${responses}</x:multistatus>'
}

// Store plays a server that keeps a single file and checks the conditions.
struct Store {
mut:
	text     string
	etag     string
	version  int
	mute     bool // does not announce the new version
	forced   int  // forced answer to writes
	requests []string
}

fn (mut s Store) answer(method string, path string, fields map[string]string, body string) (string, string, string) {
	s.requests << '${method} ${path}'
	if method == 'REPORT' {
		assert body.contains('<D:href>/calendars/personal/a%20&amp;b.ics</D:href>') || body.contains('/n1.ics')
		if s.text == '' {
			return '207 Multi-Status', '', reply('<x:response><x:href>/x</x:href><x:status>HTTP/1.1 404 Not Found</x:status></x:response>')
		}
		data := s.text.replace('&', '&amp;').replace('<', '&lt;')
		return '207 Multi-Status', '', reply('<x:response><x:href>/x</x:href><x:propstat><x:prop><x:getetag>${s.etag.replace('"', '&quot;')}</x:getetag><cal:calendar-data>${data}</cal:calendar-data></x:prop><x:status>HTTP/1.1 200 OK</x:status></x:propstat></x:response>')
	}
	if s.forced != 0 {
		return '${s.forced} No', '', ''
	}
	expected := fields['if-match']
	if (expected != '' && expected != '*' && expected != s.etag)
		|| (fields['if-none-match'] == '*' && s.text != '') {
		return '412 Precondition Failed', '', ''
	}
	if expected == '' && fields['if-none-match'] == '' {
		return '500 No condition', '', ''
	}
	s.version++
	s.etag = '"v${s.version}"'
	s.text = if method == 'DELETE' { '' } else { body }
	header := if s.mute || method == 'DELETE' { '' } else { 'ETag: ${s.etag}\r\n' }
	return '204 No Content', header, ''
}

fn (mut s Store) listen(mut listener net.TcpListener) {
	for {
		mut conn := listener.accept() or { return }
		conn.set_read_timeout(5 * time.second)
		request := conn.read_line().trim_space().split(' ')
		mut fields := map[string]string{}
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				break
			}
			fields[line.all_before(':').to_lower()] = line.all_after(':').trim_space()
		}
		mut body := []u8{len: fields['content-length'].int()}
		mut got := 0
		for got < body.len {
			got += conn.read(mut body[got..]) or { break }
		}
		status, header, answer := s.answer(request[0], request[1], fields, body.bytestr())
		conn.write_string('HTTP/1.1 ${status}\r\n${header}Content-Length: ${answer.len}\r\nConnection: close\r\n\r\n${answer}') or {}
		conn.close() or {}
	}
}

const base_file = 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:e1\nSUMMARY:Piano & voice\nDTSTART:20261224T100000Z\nDTEND:20261224T110000Z\nEND:VEVENT\nEND:VCALENDAR\n'

fn start(mut store Store) !(CalDavClient, domain.Event) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn store.listen(mut listener)
	url := 'http://127.0.0.1:${port}/calendars/personal/'
	return new_caldav_client(url, 'me', 'secret'), domain.Event{
		id:          'acc|${url}|e1#1'
		calendar_id: 'acc|${url}'
		uid:         'e1'
		title:       'Piano & voice'
		href:        '/calendars/personal/a%20&b.ics'
		etag:        '"v0"'
	}
}

fn test_edit_follows_the_known_version() {
	mut store := &Store{
		text: base_file
		etag: '"v0"'
	}
	client, event := start(mut store)!
	saved := client.save_event(event, domain.Event{ ...event, title: 'Harp' })!
	assert saved.etag == '"v1"' && saved.id == event.id
	assert store.text.contains('SUMMARY:Harp\r\n') && store.text.contains('DTSTART:20261224T100000Z')
	assert store.requests == ['REPORT /calendars/personal/', 'PUT /calendars/personal/a%20&b.ics']

	// The old version can no longer be used: nothing is sent.
	for attempt in 0 .. 2 {
		if attempt == 0 {
			client.save_event(event, domain.Event{ ...event, title: 'Lost' }) or {
				assert err.msg().contains('changed elsewhere')
				continue
			}
		} else {
			client.delete_event(event) or {
				assert err.msg().contains('changed elsewhere')
				continue
			}
		}
		assert false
	}
	assert store.requests.filter(!it.starts_with('REPORT')).len == 1

	store.forced = 403
	if _ := client.save_event(saved, domain.Event{ ...saved, title: 'Forbidden' }) {
		assert false
	} else {
		assert err.msg().contains('does not accept')
	}
	store.forced = 0
	store.mute = true
	silent := client.save_event(saved, domain.Event{ ...saved, title: 'Lute' })!
	assert silent.etag == ''
	client.delete_event(silent)!
	assert store.text == '' && store.requests.last().starts_with('DELETE')
	// Already deleted: the goal is reached.
	client.delete_event(silent)!
	if _ := client.save_event(silent, domain.Event{ ...silent, title: 'Too late' }) {
		assert false
	} else {
		assert err.msg().contains('no longer exists')
	}
}

fn test_repeated_creation_makes_no_double() {
	mut store := &Store{}
	client, model := start(mut store)!
	event := domain.Event{
		calendar_id: model.calendar_id
		uid:         'n1'
		title:       'New'
		start_time:  time.new(year: 2026, month: 12, day: 24, hour: 10)
		end_time:    time.new(year: 2026, month: 12, day: 24, hour: 11)
	}
	first := client.save_event(domain.Event{}, event)!
	assert store.requests == ['PUT /calendars/personal/n1.ics']
	assert first.id.starts_with(event.calendar_id + '|n1') && first.etag == '"v1"'
	// The answer had been lost; the title was corrected before the new attempt.
	client.save_event(domain.Event{}, domain.Event{ ...event, title: 'Corrected' })!
	assert store.text.count('BEGIN:VEVENT') == 1 && store.text.contains('SUMMARY:Corrected')
	// The created event can be edited again before the next reading.
	store.etag = first.etag
	client.save_event(first, domain.Event{ ...first, title: 'Revised' })!
	assert store.text.contains('SUMMARY:Revised')
}

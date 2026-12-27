module caldav

import domain
import net
import time

fn reply(responses string) string {
	return '<?xml version="1.0"?><x:multistatus xmlns:x="DAV:" xmlns:cal="urn:ietf:params:xml:ns:caldav">${responses}</x:multistatus>'
}

// Store joue un serveur qui garde un seul fichier et vérifie les conditions.
struct Store {
mut:
	text     string
	etag     string
	version  int
	mute     bool // n'annonce pas la nouvelle version
	forced   int  // réponse imposée aux écritures
	requests []string
}

fn (mut s Store) answer(method string, path string, fields map[string]string, body string) (string, string, string) {
	s.requests << '${method} ${path}'
	if method == 'REPORT' {
		assert body.contains('<D:href>/agendas/perso/a%20&amp;b.ics</D:href>') || body.contains('/n1.ics')
		if s.text == '' {
			return '207 Multi-Status', '', reply('<x:response><x:href>/x</x:href><x:status>HTTP/1.1 404 Not Found</x:status></x:response>')
		}
		data := s.text.replace('&', '&amp;').replace('<', '&lt;')
		return '207 Multi-Status', '', reply('<x:response><x:href>/x</x:href><x:propstat><x:prop><x:getetag>${s.etag.replace('"', '&quot;')}</x:getetag><cal:calendar-data>${data}</cal:calendar-data></x:prop><x:status>HTTP/1.1 200 OK</x:status></x:propstat></x:response>')
	}
	if s.forced != 0 {
		return '${s.forced} Non', '', ''
	}
	expected := fields['if-match']
	if (expected != '' && expected != '*' && expected != s.etag)
		|| (fields['if-none-match'] == '*' && s.text != '') {
		return '412 Precondition Failed', '', ''
	}
	if expected == '' && fields['if-none-match'] == '' {
		return '500 Sans condition', '', ''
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

const base_file = 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:e1\nSUMMARY:Piano & chant\nDTSTART:20261224T100000Z\nDTEND:20261224T110000Z\nEND:VEVENT\nEND:VCALENDAR\n'

fn start(mut store Store) !(CalDavClient, domain.Event) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn store.listen(mut listener)
	url := 'http://127.0.0.1:${port}/agendas/perso/'
	return new_caldav_client(url, 'moi', 'secret'), domain.Event{
		id:          'acc|${url}|e1#1'
		calendar_id: 'acc|${url}'
		uid:         'e1'
		title:       'Piano & chant'
		href:        '/agendas/perso/a%20&b.ics'
		etag:        '"v0"'
	}
}

fn test_edit_follows_the_known_version() {
	mut store := &Store{
		text: base_file
		etag: '"v0"'
	}
	client, event := start(mut store)!
	saved := client.save_event(event, domain.Event{ ...event, title: 'Harpe' })!
	assert saved.etag == '"v1"' && saved.id == event.id
	assert store.text.contains('SUMMARY:Harpe\r\n') && store.text.contains('DTSTART:20261224T100000Z')
	assert store.requests == ['REPORT /agendas/perso/', 'PUT /agendas/perso/a%20&b.ics']

	// L'ancienne version ne peut plus servir : rien n'est envoyé.
	for attempt in 0 .. 2 {
		if attempt == 0 {
			client.save_event(event, domain.Event{ ...event, title: 'Perdu' }) or {
				assert err.msg().contains('changer ailleurs')
				continue
			}
		} else {
			client.delete_event(event) or {
				assert err.msg().contains('changer ailleurs')
				continue
			}
		}
		assert false
	}
	assert store.requests.filter(!it.starts_with('REPORT')).len == 1

	store.forced = 403
	if _ := client.save_event(saved, domain.Event{ ...saved, title: 'Interdit' }) {
		assert false
	} else {
		assert err.msg().contains('n’accepte pas')
	}
	store.forced = 0
	store.mute = true
	silent := client.save_event(saved, domain.Event{ ...saved, title: 'Luth' })!
	assert silent.etag == ''
	client.delete_event(silent)!
	assert store.text == '' && store.requests.last().starts_with('DELETE')
	// Déjà supprimé : le but est atteint.
	client.delete_event(silent)!
	if _ := client.save_event(silent, domain.Event{ ...silent, title: 'Trop tard' }) {
		assert false
	} else {
		assert err.msg().contains('n’existe plus')
	}
}

fn test_repeated_creation_makes_no_double() {
	mut store := &Store{}
	client, model := start(mut store)!
	event := domain.Event{
		calendar_id: model.calendar_id
		uid:         'n1'
		title:       'Neuf'
		start_time:  time.new(year: 2026, month: 12, day: 24, hour: 10)
		end_time:    time.new(year: 2026, month: 12, day: 24, hour: 11)
	}
	first := client.save_event(domain.Event{}, event)!
	assert store.requests == ['PUT /agendas/perso/n1.ics']
	assert first.id.starts_with(event.calendar_id + '|n1') && first.etag == '"v1"'
	// La réponse s'était perdue ; le titre a été corrigé avant le nouvel essai.
	client.save_event(domain.Event{}, domain.Event{ ...event, title: 'Corrigé' })!
	assert store.text.count('BEGIN:VEVENT') == 1 && store.text.contains('SUMMARY:Corrigé')
	// L'événement créé peut être repris avant la lecture suivante.
	store.etag = first.etag
	client.save_event(first, domain.Event{ ...first, title: 'Repris' })!
	assert store.text.contains('SUMMARY:Repris')
}

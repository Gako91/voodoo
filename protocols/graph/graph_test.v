module graph

import domain
import net
import os
import protocols.wire
import time

struct Reply {
	status int = 200
	body   string
}

// serve replies in order and records each request: method, path and body.
fn serve(replies []Reply, seen chan string) !string {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn fn [replies, seen, port] (mut listener net.TcpListener) {
		for reply in replies {
			mut conn := listener.accept() or { return }
			conn.set_read_timeout(2 * time.second)
			mut received := ''
			mut block := []u8{len: 4096}
			for {
				count := conn.read(mut block) or { break }
				received += block[..count].bytestr()
				size := received.to_lower().all_after('content-length: ').int()
				if received.contains('\r\n\r\n')
					&& (!received.to_lower().contains('content-length: ')
						|| received.all_after('\r\n\r\n').len >= size) {
					break
				}
			}
			ok := received.contains('Bearer token') && received.contains('outlook.timezone="UTC"')
			seen <- received.all_before(' HTTP/1.1') + ' ' + received.all_after('\r\n\r\n') +
				if ok { '' } else { ' MISSING HEADER' }
			body := reply.body.replace('BASE', 'http://127.0.0.1:${port}/me')
			conn.write_string('HTTP/1.1 ${reply.status} X\r\nContent-Length: ${body.len}\r\nConnection: close\r\n\r\n${body}') or {}
			conn.close() or {}
		}
	}(mut listener)
	return 'http://127.0.0.1:${port}/me'
}

const shared_calendar = domain.Calendar{
	id:         'acc|c=1'
	account_id: 'acc'
}

fn remote_event(id string, extra string) string {
	return '{"id":"${id}","subject":"Catch-up","body":{"contentType":"text","content":"line 1\\r\\nline 2\\r\\n"},"location":{"displayName":"Room"},"start":{"dateTime":"2026-12-26T09:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-26T10:00:00.0000000","timeZone":"UTC"},"isAllDay":false,"isOrganizer":true,"attendees":[]${extra}}'
}

fn test_calendars() {
	seen := chan string{cap: 5}
	url := serve([
		Reply{ body: '{"value":[{"id":"c=1","name":"Calendar","hexColor":"#A1B2C3","canEdit":true,"isDefaultCalendar":true},{"id":"c2","name":"Holidays","hexColor":"","canEdit":false}]}' },
	], seen)!
	found := new_client(url, 'token').fetch_calendars('acc')!
	assert found.map(it.id) == ['acc|c=1', 'acc|c2']
	assert found[0].color == '#a1b2c3' && found[0].can_edit && found[0].is_default
	assert found[1].color == '' && !found[1].can_edit
	assert (<-seen).starts_with('GET /me/calendars?')
	assert clean_color('#fff;}<') == ''
}

fn test_events_of_every_page() {
	seen := chan string{cap: 5}
	url := serve([
		Reply{ body: '{"value":[${remote_event('e1', '')},${remote_event('e2', ',"isCancelled":true')}],"@odata.nextLink":"BASE/next?page=2"}' },
		Reply{ body: '{"value":[${remote_event('e3', ',"seriesMasterId":"s","attendees":[{"type":"required"}]')},{"id":"e4","subject":null,"body":null,"location":null,"isAllDay":true,"isOrganizer":true,"attendees":null,"start":{"dateTime":"2026-12-24T23:00:00.0000000"},"end":{"dateTime":"2026-12-26T23:00:00.0000000"}}]}' },
	], seen)!
	day := time.new(year: 2026, month: 12, day: 26)
	events := new_client(url, 'token').fetch_events(shared_calendar, day, day.add_days(1))!
	first := <-seen
	assert first.contains('/calendars/c%3D1/calendarView?') || first.contains('/calendars/c=1/calendarView?')
	assert (<-seen).starts_with('GET /me/next?page=2')
	assert events.map(it.id) == ['acc|e1', 'acc|e3', 'acc|e4']
	assert universal(events[0].start_time) == '2026-12-26T09:00:00'
	assert events[0].description == 'line 1\nline 2'
	assert !events[0].is_meeting && events[0].recurrence == ''
	assert events[1].is_meeting && events[1].recurrence != ''
	assert events[2].start_time.ymmdd() == '2026-12-25'
	assert events[2].end_time.format() == '2026-12-26 23:59'
	assert version(events) == version(events.clone()) && version(events) != version(events[..1])
}

fn test_token_never_leaves_for_another_server() {
	seen := chan string{cap: 5}
	url := serve([
		Reply{ body: '{"value":[],"@odata.nextLink":"https://pirate.example/x"}' },
	], seen)!
	new_client(url, 'token').fetch_calendars('acc') or {
		assert err.msg().contains('another address')
		return
	}
	assert false
}

fn test_failures() {
	seen := chan string{cap: 5}
	url := serve([
		Reply{ status: 401, body: '{"error":{"code":"InvalidAuthenticationToken"}}' },
		Reply{ status: 429 },
		Reply{ status: 403, body: '{"error":{"code":"ErrorAccessDenied"}}' },
		Reply{ status: 404 },
	], seen)!
	client := new_client(url, 'token')
	client.fetch_calendars('acc') or { assert err is wire.TokenRefused }
	client.fetch_calendars('acc') or { assert err.msg().contains('busy') }
	client.fetch_events(shared_calendar, time.now(), time.now()) or { assert err is Unreadable }
	client.delete_event(domain.Event{ id: 'acc|e1' })!
	assert seen.len == 4
}

fn test_only_changes_are_sent() {
	seen := chan string{cap: 5}
	url := serve([Reply{ body: remote_event('e1', '') },
		Reply{ status: 201, body: remote_event('e9', '') }], seen)!
	client := new_client(url, 'token')
	before := domain.Event{
		id:          'acc|e1'
		calendar_id: shared_calendar.id
		title:       'Old'
		description: 'Teams link'
		start_time:  time.new(year: 2026, month: 12, day: 26, hour: 9, second: 30)
		end_time:    time.new(year: 2026, month: 12, day: 26, hour: 10)
	}
	form := domain.EventForm{
		...domain.new_event_form(before)
		title: 'Catch-up "é"'
	}
	client.save_event(before, form.apply(before)!)!
	assert <-seen == 'PATCH /me/events/e1 {"subject":"Catch-up \\"é\\""}'
	// Nothing changed: nothing sent.
	assert client.save_event(before, before)! == before

	created := client.save_event(domain.Event{}, domain.Event{ ...before, id: '', uid: 'u1' })!
	assert created.id == 'acc|e9'
	sent := <-seen
	assert sent.starts_with('POST /me/calendars/')
	assert sent.contains('"transactionId":"u1"') && sent.contains('"Teams link"')
	assert sent.contains('"dateTime":"${universal(before.start_time)}","timeZone":"UTC"')
}

fn test_local_hours() {
	// The time shown is the system's, in winter and in summer.
	for month in [1, 7] {
		date := '2026-0${month}-15T09:00:00'
		shown := local_time(instant(Moment{date})!)
		system := time.unix(time.parse_rfc3339('${date}Z')!.unix()).local()
		assert shown.format() == system.format()
		assert universal(shown) == date
	}
	if os.getenv('TZ') == 'Europe/Paris' {
		noon := time.new(year: 2026, month: 7, day: 15, hour: 11)
		assert universal(noon) == '2026-07-15T09:00:00'
		assert universal(time.new(year: 2026, month: 1, day: 15, hour: 10)) == '2026-01-15T09:00:00'
	}
}

fn test_whole_days_end_the_next_midnight() {
	day := domain.Event{
		is_all_day: true
		start_time: time.new(year: 2026, month: 12, day: 31)
		end_time:   time.new(year: 2026, month: 12, day: 31, hour: 23, minute: 59)
	}
	fields := event_changes(domain.Event{}, day, 'Europe/Paris')
	assert fields['start'] or { '' }.str() == '{"dateTime":"2026-12-31T00:00:00","timeZone":"Europe/Paris"}'
	assert fields['end'] or { '' }.str().contains('2027-01-01T00:00:00')
	assert all_day_zones(day).last() == 'UTC'

	// A time zone unknown to Outlook is replaced.
	if all_day_zones(day).len == 2 {
		seen := chan string{cap: 5}
		url := serve([Reply{ status: 400 }, Reply{ status: 201, body: remote_event('e9', '') }], seen)!
		new_client(url, 'token').save_event(domain.Event{}, domain.Event{ ...day, calendar_id: shared_calendar.id })!
		assert !(<-seen).contains('"UTC"')
		assert (<-seen).contains('"UTC"')
	}
}

const card = '{"id":"p1","givenName":"Zoé","surname":"Hôte","companyName":null,"personalNotes":"a\\r\\nb","emailAddresses":[{"name":"Zoé","address":"z@x.fr"}],"mobilePhone":"06","businessPhones":["01","02"],"homePhones":[],"homeAddress":{"city":"Lyon"},"businessAddress":{}}'

fn test_contacts() {
	seen := chan string{cap: 9}
	url := serve([Reply{ body: '{"value":[${card}]}' }, Reply{ body: '{"value":[{"id":"f1"}]}' },
		Reply{ body: '{"value":[${card},{"id":"p2","displayName":"Grandma"}]}' }, Reply{ body: card }],
		seen)!
	client := new_client(url, 'token')
	contacts := client.fetch_contacts('acc')!
	assert contacts.map(it.full_name()) == ['Zoé Hôte', 'Grandma']
	zoe := contacts[0]
	assert zoe.id == 'acc|p1' && zoe.notes == 'a\nb'
	assert zoe.phone_numbers.map('${it.label} ${it.number}') == ['Mobile 06', 'Work 01', 'Work 02']
	assert zoe.addresses.map(it.label) == ['Home']
	for _ in 0 .. 3 {
		assert (<-seen).starts_with('GET ')
	}

	mut form := domain.new_contact_form(zoe)
	assert contact_changes(zoe, form.apply(zoe)!)!.len == 0
	form.phones[0].label = 'Home'
	client.save_contact(zoe, form.apply(zoe)!)!
	assert <-seen == 'PATCH /me/contacts/p1 {"businessPhones":["01","02"],"homePhones":["06"],"mobilePhone":""}'
	form.phones[1].label = 'Mobile'
	form.phones[2].label = 'Mobile'
	if _ := contact_changes(zoe, form.apply(zoe)!) {
		assert false, 'a number would be lost without warning'
	}
}

module app

import domain
import time

fn app_with_calendar() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email:      'me@example.com'
		host:       'smtp.example.com'
		caldav_url: 'cloud.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.state.current_view = .calendar
	return a
}

fn calendar_reading(version string, titles []string) domain.CalendarSnapshot {
	calendar := domain.Calendar{
		id:         'acc|personal'
		account_id: 'acc'
		name:       'Personal'
		color:      '#e67c73'
		version:    version
	}
	now := time.now()
	return domain.CalendarSnapshot{
		account_id: 'acc'
		source_url: 'https://cloud.example.com'
		username:   'me@example.com'
		calendars:  [calendar]
		updates:    [
			domain.CalendarUpdate{
				calendar: calendar
				events:   titles.map(domain.Event{
					id:          'acc|personal|${it}'
					calendar_id: 'acc|personal'
					title:       it
					start_time:  now
					end_time:    now.add(time.hour)
				})
			},
		]
	}
}

fn sync_calendar(mut a App, s domain.CalendarSnapshot) ! {
	a.handle('btn_sync')
	assert a.take_calendar_requests()!.len == 1
	assert a.take_calendar_requests()!.len == 0, 'one reading at a time'
	a.finish_calendar_sync([s], [], [])
	a.handle('refresh')
}

fn test_online_events_are_shown_but_not_editable() {
	mut a := app_with_calendar()!
	assert a.state.accounts[0].caldav_url == 'https://cloud.example.com'
	sync_calendar(mut a, calendar_reading('1', ['Dentist', 'Piano']))!
	assert a.state.events.map(it.title) == ['Dentist', 'Piano']
	assert a.state.upcoming.len == 2
	assert a.state.calendar(a.state.events[0])?.name == 'Personal'

	a.handle('event_acc|personal|Piano')
	assert !a.state.editing_event
	assert a.state.viewed_event?.title == 'Piano'
	a.handle('btn_add_event')
	assert a.state.viewed_event == none
	a.apply_fields({
		'event_title': 'Local'
	})
	a.handle('btn_save_event')

	// A new reading replaces the online calendar, never the local events.
	sync_calendar(mut a, calendar_reading('2', ['Piano']))!
	mut titles := a.state.events.map(it.title)
	titles.sort()
	assert titles == ['Local', 'Piano']

	// Calendar deleted on the server.
	sync_calendar(mut a, domain.CalendarSnapshot{ ...calendar_reading('', []), calendars: [], updates: [] })!
	assert a.state.events.map(it.title) == ['Local']
	assert a.state.calendars.len == 0
}

fn test_failed_reading_keeps_events() {
	mut a := app_with_calendar()!
	sync_calendar(mut a, calendar_reading('1', ['Piano']))!
	a.handle('btn_sync')
	a.take_calendar_requests()!
	a.finish_calendar_sync([], [], ['outage'])
	a.handle('refresh')
	assert a.state.calendar_error == 'outage'
	assert a.state.events.len == 1
}

fn test_changed_or_removed_account_forgets_its_calendars() {
	mut a := app_with_calendar()!
	sync_calendar(mut a, calendar_reading('1', ['Piano']))!
	a.handle('btn_sync')
	a.take_calendar_requests()!
	mut form := domain.new_account_form(a.state.accounts[0])
	form.caldav_url = 'https://other.example.com'
	a.save_account(form.apply(a.state.accounts[0])!)!
	a.handle('refresh')
	assert a.state.events.len == 0
	// Late response from the old server.
	a.finish_calendar_sync([calendar_reading('1', ['Piano'])], [], [])
	a.handle('refresh')
	assert a.state.events.len == 0
	assert a.state.wants_calendar_sync()

	mut b := app_with_calendar()!
	sync_calendar(mut b, calendar_reading('1', ['Piano']))!
	b.remove_account('acc')!
	b.handle('refresh')
	assert b.state.events.len == 0
}

fn test_calendar_address_must_be_encrypted() {
	for url in ['http://cloud.example.com', 'ftp://x.fr', 'https://', 'https://me:pwd@x.fr'] {
		form := domain.AccountForm{ email: 'a@b.fr', host: 'smtp.b.fr', caldav_url: url }
		if _ := form.apply(domain.Account{}) {
			assert false, url
		}
	}
}

fn online_calendar(version string, events []domain.Event) domain.CalendarSnapshot {
	base := calendar_reading(version, [])
	calendar := domain.Calendar{
		...base.calendars[0]
		can_edit: true
	}
	return domain.CalendarSnapshot{
		...base
		calendars: [calendar]
		updates:   [
			domain.CalendarUpdate{
				calendar: calendar
				events:   events
			},
		]
	}
}

fn dated(key string, title string, etag string) domain.Event {
	now := time.now()
	noon := time.new(year: now.year, month: now.month, day: 10, hour: 12)
	return domain.Event{
		id:          'acc|personal|u#${key}'
		calendar_id: 'acc|personal'
		uid:         'u'
		title:       title
		start_time:  noon
		end_time:    noon.add(time.hour)
		recurrence:  'FREQ=DAILY'
		href:        '/u.ics'
		etag:        etag
	}
}

fn test_caldav_edits_follow_the_file_version() {
	mut a := app_with_calendar()!
	defer {
		a.close()
	}
	sync_calendar(mut a, online_calendar('1', [dated('1', 'One', 'v1'), dated('2', 'Two', 'v1')]))!
	a.handle('btn_add_event')
	assert a.state.event_form.calendar_id == 'acc|personal', 'the only online calendar is suggested'
	a.handle('btn_cancel_event')

	a.handle('event_acc|personal|u#1')
	a.apply_fields({
		'event_title': 'One again'
	})
	a.handle('btn_save_event')
	edit := a.take_online_edit() or { panic('expected a request') }
	assert edit.event_before.title == 'One' && edit.event_before.etag == 'v1'
	a.finish_online_edit(domain.OnlineResult{ event: domain.Event{ ...edit.event, etag: 'v2' } },
		'')
	assert a.state.status_message == 'Event saved ${edit.account.online_place()}'
	// The other date is in the same file: it follows its version.
	a.handle('event_acc|personal|u#2')
	a.handle('btn_delete_event')
	again := a.take_online_edit() or { panic('expected a deletion') }
	assert again.event.etag == 'v2'
}

fn test_conflict_keeps_both_changes() {
	mut a := app_with_calendar()!
	defer {
		a.close()
	}
	sync_calendar(mut a, online_calendar('1', [dated('1', 'One', 'v1')]))!
	a.handle('event_acc|personal|u#1')
	a.apply_fields({
		'event_location': 'Room 3'
	})
	a.handle('btn_save_event')
	a.take_online_edit() or { panic('expected a request') }
	a.finish_online_edit(domain.OnlineResult{}, 'changed elsewhere')
	assert a.state.editing_event
	assert a.take_calendar_requests()!.len == 1, 'read again at once'
	a.finish_calendar_sync([online_calendar('2', [dated('1', 'Title changed elsewhere', 'v2')])], [], [])
	a.handle('btn_save_event')
	edit := a.take_online_edit() or { panic('expected a retry') }
	assert edit.event.title == 'Title changed elsewhere' && edit.event.location == 'Room 3'
	assert edit.event_before.etag == 'v2'
}

module app

import domain
import time

fn app_with_calendar() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email:      'moi@example.com'
		host:       'smtp.example.com'
		caldav_url: 'cloud.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.state.current_view = .calendar
	return a
}

fn agenda(version string, titles []string) domain.CalendarSnapshot {
	calendar := domain.Calendar{
		id:         'acc|perso'
		account_id: 'acc'
		name:       'Perso'
		color:      '#e67c73'
		version:    version
	}
	now := time.now()
	return domain.CalendarSnapshot{
		account_id: 'acc'
		source_url: 'https://cloud.example.com'
		username:   'moi@example.com'
		calendars:  [calendar]
		updates:    [
			domain.CalendarUpdate{
				calendar: calendar
				events:   titles.map(domain.Event{
					id:          'acc|perso|${it}'
					calendar_id: 'acc|perso'
					title:       it
					start_time:  now
					end_time:    now.add(time.hour)
				})
			},
		]
	}
}

fn sync_agenda(mut a App, s domain.CalendarSnapshot) ! {
	a.handle('btn_sync')
	assert a.take_calendar_requests()!.len == 1
	assert a.take_calendar_requests()!.len == 0, 'une lecture à la fois'
	a.finish_calendar_sync([s], [])
	a.handle('refresh')
}

fn test_online_events_are_shown_but_not_editable() {
	mut a := app_with_calendar()!
	assert a.state.accounts[0].caldav_url == 'https://cloud.example.com'
	sync_agenda(mut a, agenda('1', ['Dentiste', 'Piano']))!
	assert a.state.events.map(it.title) == ['Dentiste', 'Piano']
	assert a.state.upcoming.len == 2
	assert a.state.calendar(a.state.events[0])?.name == 'Perso'

	a.handle('event_acc|perso|Piano')
	assert !a.state.editing_event
	assert a.state.viewed_event?.title == 'Piano'
	a.handle('btn_add_event')
	assert a.state.viewed_event == none
	a.apply_fields({
		'event_title': 'Local'
	})
	a.handle('btn_save_event')

	// Une nouvelle lecture remplace l'agenda, jamais les événements locaux.
	sync_agenda(mut a, agenda('2', ['Piano']))!
	mut titles := a.state.events.map(it.title)
	titles.sort()
	assert titles == ['Local', 'Piano']

	// Agenda supprimé sur le serveur.
	sync_agenda(mut a, domain.CalendarSnapshot{ ...agenda('', []), calendars: [], updates: [] })!
	assert a.state.events.map(it.title) == ['Local']
	assert a.state.calendars.len == 0
}

fn test_failed_reading_keeps_events() {
	mut a := app_with_calendar()!
	sync_agenda(mut a, agenda('1', ['Piano']))!
	a.handle('btn_sync')
	a.take_calendar_requests()!
	a.finish_calendar_sync([], ['panne'])
	a.handle('refresh')
	assert a.state.calendar_error == 'panne'
	assert a.state.events.len == 1
}

fn test_changed_or_removed_account_forgets_its_calendars() {
	mut a := app_with_calendar()!
	sync_agenda(mut a, agenda('1', ['Piano']))!
	a.handle('btn_sync')
	a.take_calendar_requests()!
	mut form := domain.new_account_form(a.state.accounts[0])
	form.caldav_url = 'https://autre.example.com'
	a.save_account(form.apply(a.state.accounts[0])!)!
	a.handle('refresh')
	assert a.state.events.len == 0
	// Réponse tardive de l'ancien serveur.
	a.finish_calendar_sync([agenda('1', ['Piano'])], [])
	a.handle('refresh')
	assert a.state.events.len == 0
	assert a.state.wants_calendar_sync()

	mut b := app_with_calendar()!
	sync_agenda(mut b, agenda('1', ['Piano']))!
	b.remove_account('acc')!
	b.handle('refresh')
	assert b.state.events.len == 0
}

fn test_calendar_address_must_be_encrypted() {
	for url in ['http://cloud.example.com', 'ftp://x.fr', 'https://', 'https://moi:mdp@x.fr'] {
		form := domain.AccountForm{ email: 'a@b.fr', host: 'smtp.b.fr', caldav_url: url }
		if _ := form.apply(domain.Account{}) {
			assert false, url
		}
	}
}

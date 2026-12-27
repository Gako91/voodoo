module app

import domain
import time

const graph = 'https://graph.microsoft.com/v1.0/me'

fn outlook_app() !App {
	mut a := new_application(':memory:')!
	a.save_account(domain.Account{
		id:            'acc'
		email_address: 'moi@outlook.fr'
		provider:      .microsoft
		caldav_url:    graph
	})!
	a.take_calendar_requests()!
	a.finish_calendar_sync([reading('1', [event('e1', 'Dentiste')], [person('p1', 'Zoé')])], [], [])
	a.handle('nav_calendar')
	return a
}

fn event(id string, title string) domain.Event {
	now := time.now()
	noon := time.new(year: now.year, month: now.month, day: now.day, hour: 12)
	return domain.Event{
		id:          'acc|${id}'
		calendar_id: 'acc|perso'
		title:       title
		start_time:  noon
		end_time:    noon.add(time.hour)
	}
}

fn person(id string, name string) domain.Contact {
	return domain.Contact{
		id:         'acc|${id}'
		account_id: 'acc'
		first_name: name
	}
}

fn reading(version string, events []domain.Event, contacts ?[]domain.Contact) domain.CalendarSnapshot {
	calendar := domain.Calendar{
		id:         'acc|perso'
		account_id: 'acc'
		name:       'Calendrier'
		version:    version
		can_edit:   true
		is_default: true
	}
	return domain.CalendarSnapshot{
		account_id: 'acc'
		source_url: graph
		calendars:  [calendar]
		updates:    [
			domain.CalendarUpdate{
				calendar: calendar
				events:   events
			},
		]
		contacts:   contacts
	}
}

fn test_event_is_kept_open_until_outlook_confirms() {
	mut a := outlook_app()!
	defer {
		a.close()
	}
	a.handle('btn_add_event')
	assert a.state.event_form.calendar_id == 'acc|perso'
	a.apply_fields({
		'event_title': 'Piano'
	})
	a.handle('btn_save_event')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.action == .save_event && edit.event.title == 'Piano'
	assert edit.event_before.id == '' && edit.event.uid != ''
	assert a.take_online_edit() == none
	a.handle('event_acc|e1')
	assert a.state.status_kind == .error
	assert a.state.event_form.title == 'Piano', 'la saisie est figée pendant l’envoi'

	a.finish_online_edit(domain.OnlineResult{}, 'panne')
	assert a.state.editing_event && a.state.status_message.contains('panne')
	a.handle('btn_save_event')
	again := a.take_online_edit() or { panic('nouvel essai attendu') }
	assert again.event.uid == edit.event.uid, 'un nouvel essai ne fait pas de doublon'
	a.finish_online_edit(domain.OnlineResult{ event: event('e2', 'Piano') }, '')
	a.handle('refresh')
	assert !a.state.editing_event
	assert a.state.events.map(it.title) == ['Dentiste', 'Piano']
}

fn test_older_reading_does_not_undo_an_edit() {
	mut a := outlook_app()!
	defer {
		a.close()
	}
	a.handle('btn_sync')
	assert a.take_calendar_requests()!.len == 1
	a.handle('event_acc|e1')
	assert a.state.editing_event
	a.handle('btn_delete_event')
	a.take_online_edit() or { panic('envoi attendu') }
	a.finish_online_edit(domain.OnlineResult{}, '')
	a.finish_calendar_sync([reading('2', [event('e1', 'Dentiste')], none)], [], [])
	a.handle('refresh')
	assert a.state.events.len == 0
	assert a.state.wants_calendar_sync(), 'une nouvelle lecture est demandée'
}

fn test_meetings_and_foreign_calendars_are_read_only() {
	mut a := outlook_app()!
	defer {
		a.close()
	}
	a.handle('btn_sync')
	a.take_calendar_requests()!
	meeting := domain.Event{
		...event('e1', 'Réunion')
		is_meeting: true
	}
	a.finish_calendar_sync([reading('2', [meeting], none)], [], [])
	a.handle('event_acc|e1')
	assert !a.state.editing_event && a.state.viewed_event != none
	a.state.event_form = domain.new_event_form(meeting)
	a.state.calendars[0].can_edit = false
	a.handle('btn_save_event')
	assert !a.state.is_saving_online()
}

fn test_contacts_of_an_account() {
	mut a := outlook_app()!
	defer {
		a.close()
	}
	a.handle('nav_contacts')
	assert a.state.contacts.map(it.first_name) == ['Zoé']
	a.handle('btn_add_contact')
	assert a.state.contact_form.account_id == 'acc'
	a.handle('contacts_in_local')
	a.apply_fields({
		'contact_first_name': 'Ana'
	})
	a.handle('btn_save_contact')
	assert !a.state.is_saving_online() && a.state.contacts.len == 2

	a.handle('contact_acc|p1')
	a.handle('btn_edit_contact')
	a.apply_fields({
		'contact_last_name': 'Hôte'
	})
	a.handle('btn_save_contact')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.contact_before.last_name == '' && edit.contact.last_name == 'Hôte'
	a.finish_online_edit(domain.OnlineResult{ contact: edit.contact }, '')
	a.handle('refresh')
	assert a.state.selected_contact()?.last_name == 'Hôte'

	// Une lecture sans contacts garde ceux qu'on a ; une liste vide les retire.
	a.take_calendar_requests()!
	a.finish_calendar_sync([reading('3', [], none)], [], ['Contacts : panne'])
	a.handle('refresh')
	assert a.state.contacts.len == 2
	a.handle('btn_sync')
	a.take_calendar_requests()!
	a.finish_calendar_sync([reading('4', [], []domain.Contact{})], [], [])
	a.handle('refresh')
	assert a.state.contacts.map(it.first_name) == ['Ana']
}

fn test_removed_account_takes_its_contacts_away() {
	mut a := outlook_app()!
	defer {
		a.close()
	}
	a.handle('nav_contacts')
	a.handle('contact_acc|p1')
	a.handle('btn_delete_contact')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.action == .delete_contact
	a.remove_account('acc')!
	a.finish_online_edit(domain.OnlineResult{ contact: edit.contact }, '')
	a.handle('refresh')
	assert a.state.contacts.len == 0
}

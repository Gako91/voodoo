module app

import domain
import i18n
import storage

// is_saving_online tells that a change is not yet confirmed by the server; the
// form stays open and frozen until then.
pub fn (s AppState) is_saving_online() bool {
	return s.online_edit != none
}

pub fn (s AppState) wants_online_edit() bool {
	return s.online_edit != none && !s.online_edit_sent
}

// online_place names the place where the current change is sent.
pub fn (s AppState) online_place() string {
	edit := s.online_edit or { return '' }
	return edit.account.online_place()
}

fn (s AppState) check_online_edit() ! {
	if s.is_saving_online() {
		return error(i18n.tr('Saving in progress, please wait a moment'))
	}
}

// graph_accounts are the accounts whose contacts are in Outlook.
pub fn (s AppState) graph_accounts() []domain.Account {
	return s.accounts.filter(it.uses_graph())
}

fn (mut a App) request_online_edit(edit domain.OnlineEdit) ! {
	a.state.check_online_edit()!
	a.state.online_edit = edit
	a.state.online_edit_sent = false
}

pub fn (mut a App) take_online_edit() ?domain.OnlineEdit {
	if !a.state.wants_online_edit() {
		return none
	}
	a.state.online_edit_sent = true
	return a.state.online_edit
}

// finish_online_edit stores what the server has saved. After a failure, the form
// stays open.
pub fn (mut a App) finish_online_edit(result domain.OnlineResult, failure string) {
	edit := a.state.online_edit or { return }
	a.state.online_edit = none
	// A reading started before this change does not contain it.
	a.state.online_edits++
	if failure != '' {
		a.state.set_error(i18n.tr('Change not saved: {0}', failure))
		// The event may have changed elsewhere: the next attempt will start from there.
		a.request_calendar_sync()
		return
	}
	// The account may have been deleted, or changed servers, in the meantime.
	account := a.state.account(edit.account.id) or { return }
	if account.caldav_url != edit.account.caldav_url
		|| account.carddav_url != edit.account.carddav_url {
		return
	}
	a.store_online_edit(edit, result) or {
		a.state.set_error(i18n.tr('Saved {0}, but not in Voodoo: {1}', account.online_place(),
			err.str()))
	}
	a.request_calendar_sync()
}

fn (mut a App) store_online_edit(edit domain.OnlineEdit, result domain.OnlineResult) ! {
	mut events := storage.new_calendar_repository(&a.db)
	mut contacts := storage.new_contact_repository(&a.db)
	place := edit.account.online_place()
	match edit.action {
		.save_event {
			a.state.editing_event = false
			a.state.month = result.event.start_time
			events.save_event(result.event)!
			events.keep_etag(result.event)!
			events.forget_version(result.event.calendar_id)!
			a.state.set_success(i18n.tr('Event saved {0}', place))
		}
		.delete_event {
			a.state.editing_event = false
			events.delete_event(edit.event.id)!
			events.keep_etag(result.event)!
			events.forget_version(edit.event.calendar_id)!
			a.state.set_success(i18n.tr('Event deleted {0}', place))
		}
		.save_contact {
			a.state.editing_contact = false
			a.state.selected_contact_id = result.contact.id
			contacts.save_contact(result.contact)!
			a.state.set_success(i18n.tr('Contact saved {0}', place))
		}
		.delete_contact {
			a.state.selected_contact_id = ''
			contacts.delete_contact(edit.contact.id)!
			a.state.set_success(i18n.tr('Contact deleted {0}', place))
		}
	}
}

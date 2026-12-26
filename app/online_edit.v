module app

import domain
import storage

// is_saving_online indique qu'une modification n'est pas encore confirmée par
// Outlook ; le formulaire reste ouvert et figé jusque-là.
pub fn (s AppState) is_saving_online() bool {
	return s.online_edit != none
}

pub fn (s AppState) wants_online_edit() bool {
	return s.online_edit != none && !s.online_edit_sent
}

fn (s AppState) check_online_edit() ! {
	if s.is_saving_online() {
		return error('Enregistrement en cours chez Outlook, patientez un instant')
	}
}

// graph_accounts sont les comptes où de nouveaux contacts peuvent être créés.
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

// finish_online_edit range ce que le serveur a enregistré. Après un échec, la
// saisie reste ouverte.
pub fn (mut a App) finish_online_edit(result domain.OnlineResult, failure string) {
	edit := a.state.online_edit or { return }
	a.state.online_edit = none
	// Une lecture commencée avant cette modification ne la contient pas.
	a.state.online_edits++
	if failure != '' {
		a.state.set_error('Outlook n’a rien enregistré : ${failure}')
		return
	}
	// Le compte a pu être supprimé entre-temps.
	account := a.state.account(edit.account.id) or { return }
	if !account.uses_graph() {
		return
	}
	a.store_online_edit(edit, result) or {
		a.state.set_error('Enregistré chez Outlook, mais pas dans Voodoo : ${err}')
	}
	a.request_calendar_sync()
}

fn (mut a App) store_online_edit(edit domain.OnlineEdit, result domain.OnlineResult) ! {
	mut events := storage.new_calendar_repository(&a.db)
	mut contacts := storage.new_contact_repository(&a.db)
	match edit.action {
		.save_event {
			a.state.editing_event = false
			a.state.month = result.event.start_time
			events.save_event(result.event)!
			events.forget_version(result.event.calendar_id)!
			a.state.set_success('Événement enregistré chez Outlook')
		}
		.delete_event {
			a.state.editing_event = false
			events.delete_event(edit.event.id)!
			events.forget_version(edit.event.calendar_id)!
			a.state.set_success('Événement supprimé chez Outlook')
		}
		.save_contact {
			a.state.editing_contact = false
			a.state.selected_contact_id = result.contact.id
			contacts.save_contact(result.contact)!
			a.state.set_success('Contact enregistré chez Outlook')
		}
		.delete_contact {
			a.state.selected_contact_id = ''
			contacts.delete_contact(edit.contact.id)!
			a.state.set_success('Contact supprimé chez Outlook')
		}
	}
}

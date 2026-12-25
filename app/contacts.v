module app

import domain
import rand
import storage
import time

// check_contact_form refuse d'abandonner une saisie sans décision explicite.
fn (a &App) check_contact_form() ! {
	if a.state.editing_contact && a.state.contact_form != a.state.contact_form_start {
		return error("Enregistrez ou annulez d'abord la fiche en cours")
	}
}

fn (mut a App) new_contact() ! {
	a.check_contact_form()!
	a.state.contact_form = domain.ContactForm{}
	a.state.contact_form_start = a.state.contact_form
	a.state.editing_contact = true
}

fn (mut a App) edit_contact() {
	contact := a.state.selected_contact() or { return }
	a.state.contact_form = domain.new_contact_form(contact)
	a.state.contact_form_start = domain.new_contact_form(contact)
	a.state.editing_contact = true
}

fn (mut a App) save_contact() ! {
	form := a.state.contact_form
	mut repo := storage.new_contact_repository(&a.db)
	base := if form.id == '' {
		id := rand.uuid_v4()
		domain.Contact{
			id:         id
			vcard_uid:  id
			account_id: local_id
			created_at: time.now()
		}
	} else {
		repo.get_contact(form.id)!
	}
	contact := form.apply(base)!
	repo.save_contact(contact)!
	a.state.selected_contact_id = contact.id
	a.state.editing_contact = false
	a.state.set_success('Contact enregistré')
}

fn (mut a App) delete_contact() ! {
	mut repo := storage.new_contact_repository(&a.db)
	repo.delete_contact(a.state.selected_contact_id)!
	a.state.selected_contact_id = ''
	a.state.editing_contact = false
	a.state.set_success('Contact supprimé')
}

fn (mut a App) write_to_contact() {
	contact := a.state.selected_contact() or { return }
	if contact.emails.len > 0 {
		a.start_draft(domain.Draft{
			to: contact.emails[0].address
		})
	}
}

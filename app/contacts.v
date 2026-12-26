module app

import domain
import rand
import storage
import time

// check_contact_form refuse d'abandonner une saisie sans décision explicite.
fn (a &App) check_contact_form() ! {
	a.state.check_online_edit()!
	if a.state.editing_contact && a.state.contact_form != a.state.contact_form_start {
		return error("Enregistrez ou annulez d'abord la fiche en cours")
	}
}

fn (mut a App) new_contact() ! {
	a.check_contact_form()!
	a.state.contact_form = domain.ContactForm{
		account_id: a.state.default_contacts()
		phones:     [domain.PhoneNumber{
			label: domain.phone_mobile
		}]
	}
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
		id := if form.account_id == local_id { rand.uuid_v4() } else { '' }
		domain.Contact{
			id:         id
			vcard_uid:  id
			account_id: form.account_id
			created_at: time.now()
		}
	} else {
		repo.get_contact(form.id)!
	}
	contact := form.apply(base)!
	if contact.account_id != local_id {
		a.request_online_edit(
			account:        a.state.contact_account(contact)!
			action:         .save_contact
			contact_before: if form.id == '' { domain.Contact{} } else { base }
			contact:        contact
		)!
		return
	}
	repo.save_contact(contact)!
	a.state.selected_contact_id = contact.id
	a.state.editing_contact = false
	a.state.set_success('Contact enregistré')
}

fn (mut a App) delete_contact() ! {
	mut repo := storage.new_contact_repository(&a.db)
	contact := repo.get_contact(a.state.selected_contact_id)!
	if contact.account_id != local_id {
		a.request_online_edit(
			account: a.state.contact_account(contact)!
			action:  .delete_contact
			contact: contact
		)!
		return
	}
	repo.delete_contact(contact.id)!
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

// default_contacts est le carnet proposé pour une nouvelle fiche.
fn (s AppState) default_contacts() string {
	accounts := s.graph_accounts()
	return if accounts.len > 0 { accounts[0].id } else { local_id }
}

// contact_account trouve le compte où écrire cette fiche.
fn (s AppState) contact_account(contact domain.Contact) !domain.Account {
	account := s.account(contact.account_id) or { return error('Ce compte n’existe plus') }
	if !account.uses_graph() {
		return error('Ce compte ne donne pas accès à ses contacts')
	}
	return account
}

// choose_contacts change le carnet d'une fiche en cours de création.
fn (mut a App) choose_contacts(account_id string) {
	if a.state.contact_form.id == ''
		&& (account_id == local_id || a.state.graph_accounts().any(it.id == account_id)) {
		a.state.contact_form.account_id = account_id
	}
}

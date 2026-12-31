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
		uid:    rand.uuid_v4()
		phones: [domain.PhoneNumber{
			label: domain.phone_mobile
		}]
	}
	a.choose_contacts(a.state.default_contacts())
	a.state.contact_form_start = a.state.contact_form
	a.state.editing_contact = true
}

fn (mut a App) edit_contact() {
	contact := a.state.selected_contact() or { return }
	if !a.state.can_edit_contact(contact) {
		return
	}
	a.state.contact_form = domain.new_contact_form(contact)
	a.state.contact_form_start = domain.new_contact_form(contact)
	a.state.editing_contact = true
}

fn (mut a App) save_contact() ! {
	mut form := a.state.contact_form
	mut repo := storage.new_contact_repository(&a.db)
	base := if form.id == '' {
		domain.Contact{
			id:         if form.account_id == local_id { form.uid } else { '' }
			vcard_uid:  form.uid
			book_id:    form.book_id
			account_id: form.account_id
			created_at: time.now()
		}
	} else {
		repo.get_contact(form.id)!
	}
	if form.id != '' && base.account_id != local_id {
		form = form.rebase(a.state.contact_form_start, domain.new_contact_form(base))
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

// recipients renvoie les adresses proposées pendant la saisie d'un destinataire.
pub fn (mut a App) recipients() ![]domain.EmailAddress {
	mut repo := storage.new_contact_repository(&a.db)
	return repo.list_addresses()!
}

// can_be_contact écarte les adresses de l'utilisateur et les expéditeurs sans adresse.
pub fn (s AppState) can_be_contact(person domain.EmailAddress) bool {
	return person.address.contains('@')
		&& !s.accounts.any(it.email_address.to_lower() == person.address.to_lower())
}

// add_sender crée la fiche de l'expéditeur d'un message : dans le carnet en
// ligne du compte qui l'a reçu, sinon sur cet ordinateur.
fn (mut a App) add_sender(email_id string) ! {
	mut mails := storage.new_mail_repository(&a.db)
	email := mails.get_email_by_id(email_id)!
	if !a.state.can_be_contact(email.from) {
		return
	}
	mut repo := storage.new_contact_repository(&a.db)
	if email.from.address.to_lower() in repo.known_addresses()! {
		a.state.set_status('Cette adresse est déjà dans vos contacts')
		return
	}
	contact := domain.new_sender_contact(email.from)
	if account := a.state.account(email.account_id) {
		books := repo.list_books()!.filter(it.account_id == account.id && it.can_edit)
		if account.uses_graph() || books.len > 0 {
			// L'enregistrement en ligne ferme la fiche en cours.
			a.check_contact_form()!
			a.request_online_edit(
				account: account
				action:  .save_contact
				contact: domain.Contact{
					...contact
					account_id: account.id
					book_id:    if books.len > 0 { books[0].id } else { '' }
					vcard_uid:  rand.uuid_v4()
				}
			)!
			return
		}
	}
	id := rand.uuid_v4()
	repo.save_contact(domain.Contact{
		...contact
		id:         id
		vcard_uid:  id
		account_id: local_id
	})!
	a.state.set_success('Contact ajouté : ${contact.full_name()}')
}

fn (mut a App) write_to_contact() {
	contact := a.state.selected_contact() or { return }
	if contact.emails.len > 0 {
		a.start_draft(domain.Draft{
			to: contact.emails[0].address
		})
	}
}

// editable_books sont les carnets CardDAV qui acceptent de nouvelles fiches.
pub fn (s AppState) editable_books() []domain.AddressBook {
	return s.books.filter(it.can_edit)
}

// default_contacts est le carnet proposé pour une nouvelle fiche.
fn (s AppState) default_contacts() string {
	accounts := s.graph_accounts()
	if accounts.len > 0 {
		return accounts[0].id
	}
	books := s.editable_books()
	return if books.len > 0 { books[0].id } else { local_id }
}

// can_edit_contact écarte les fiches d'un carnet en lecture seule.
pub fn (s AppState) can_edit_contact(contact domain.Contact) bool {
	return contact.book_id == '' || s.editable_books().any(it.id == contact.book_id)
}

// contact_account trouve le compte où écrire cette fiche.
fn (s AppState) contact_account(contact domain.Contact) !domain.Account {
	account := s.account(contact.account_id) or { return error('Ce compte n’existe plus') }
	if account.contacts_url() == '' {
		return error('Ce compte ne donne pas accès à ses contacts')
	}
	return account
}

// choose_contacts change le carnet d'une fiche en cours de création. `id` désigne
// un compte Outlook, un carnet CardDAV ou cet ordinateur.
fn (mut a App) choose_contacts(id string) {
	if a.state.contact_form.id != '' {
		return
	}
	mut account_id, mut book_id := id, ''
	for book in a.state.editable_books() {
		if book.id == id {
			account_id, book_id = book.account_id, book.id
		}
	}
	if book_id != '' || id == local_id || a.state.graph_accounts().any(it.id == id) {
		a.state.contact_form.account_id = account_id
		a.state.contact_form.book_id = book_id
	}
}

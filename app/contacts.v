module app

import domain
import i18n
import rand
import storage
import time

// check_contact_form refuses to drop unsaved input without an explicit decision.
fn (a &App) check_contact_form() ! {
	a.state.check_online_edit()!
	if a.state.editing_contact && a.state.contact_form != a.state.contact_form_start {
		return error(i18n.tr('Save or cancel the current contact first'))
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
	a.state.set_success(i18n.tr('Contact saved'))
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
	a.state.set_success(i18n.tr('Contact deleted'))
}

// recipients returns the addresses suggested while a recipient is being typed.
pub fn (mut a App) recipients() ![]domain.EmailAddress {
	mut repo := storage.new_contact_repository(&a.db)
	return repo.list_addresses()!
}

// can_be_contact rules out the user's own addresses and senders without an address.
pub fn (s AppState) can_be_contact(person domain.EmailAddress) bool {
	return person.address.contains('@')
		&& !s.accounts.any(it.email_address.to_lower() == person.address.to_lower())
}

// add_sender creates a contact for the sender of a message: in the online address
// book of the account that received it, otherwise on this computer.
fn (mut a App) add_sender(email_id string) ! {
	mut mails := storage.new_mail_repository(&a.db)
	email := mails.get_email_by_id(email_id)!
	if !a.state.can_be_contact(email.from) {
		return
	}
	mut repo := storage.new_contact_repository(&a.db)
	if email.from.address.to_lower() in repo.known_addresses()! {
		a.state.set_status(i18n.tr('This address is already in your contacts'))
		return
	}
	contact := domain.new_sender_contact(email.from)
	if account := a.state.account(email.account_id) {
		books := repo.list_books()!.filter(it.account_id == account.id && it.can_edit)
		if account.uses_graph() || books.len > 0 {
			// Saving online closes the contact being edited.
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
	a.state.set_success(i18n.tr('Contact added: {0}', contact.full_name()))
}

fn (mut a App) write_to_contact() {
	contact := a.state.selected_contact() or { return }
	if contact.emails.len > 0 {
		a.start_draft(domain.Draft{
			to: contact.emails[0].address
		})
	}
}

// editable_books are the CardDAV address books that accept new contacts.
pub fn (s AppState) editable_books() []domain.AddressBook {
	return s.books.filter(it.can_edit)
}

// default_contacts is the address book suggested for a new contact.
fn (s AppState) default_contacts() string {
	accounts := s.graph_accounts()
	if accounts.len > 0 {
		return accounts[0].id
	}
	books := s.editable_books()
	return if books.len > 0 { books[0].id } else { local_id }
}

// can_edit_contact rules out the contacts of a read-only address book.
pub fn (s AppState) can_edit_contact(contact domain.Contact) bool {
	return contact.book_id == '' || s.editable_books().any(it.id == contact.book_id)
}

// contact_account finds the account through which to write this contact.
fn (s AppState) contact_account(contact domain.Contact) !domain.Account {
	account := s.account(contact.account_id) or {
		return error(i18n.tr('This account no longer exists'))
	}
	if account.contacts_url() == '' {
		return error(i18n.tr('This account does not give access to its contacts'))
	}
	return account
}

// choose_contacts changes the address book of a contact being created. `id` stands
// for an Outlook account, a CardDAV address book or this computer.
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

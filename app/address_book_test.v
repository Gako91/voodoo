module app

import domain

fn app_with_books() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email:       'me@example.com'
		host:        'smtp.example.com'
		carddav_url: 'cloud.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.state.current_view = .contacts
	return a
}

fn book(id string, version string) domain.AddressBook {
	return domain.AddressBook{
		id:         'acc|${id}'
		account_id: 'acc'
		name:       id
		version:    version
	}
}

fn update(b domain.AddressBook, names []string) domain.BookUpdate {
	return domain.BookUpdate{
		book:     b
		contacts: names.map(domain.Contact{
			id:         '${b.id}/${it}'
			account_id: 'acc'
			book_id:    b.id
			last_name:  it
			emails:     [domain.ContactEmail{
				address: '${it.to_lower()}@example.com'
			}]
		})
	}
}

fn reading(books []domain.AddressBook, updates []domain.BookUpdate) domain.BooksSnapshot {
	return domain.BooksSnapshot{
		account_id: 'acc'
		source_url: 'https://cloud.example.com'
		username:   'me@example.com'
		books:      books
		updates:    updates
	}
}

fn sync_books(mut a App, snapshot domain.BooksSnapshot, errors []string) ! {
	a.handle('btn_sync')
	assert a.take_calendar_requests()!.len == 1
	a.finish_calendar_sync([], [snapshot], errors)
	a.handle('refresh')
}

fn names(a &App) []string {
	return a.state.contacts.map(it.last_name)
}

fn test_books_follow_the_server() {
	mut a := app_with_books()!
	assert a.state.reads_contacts() && !a.state.reads_calendars()
	buddies, club := book('buddies', '1'), book('club', '1')
	// The "club" address book could not be read.
	sync_books(mut a, reading([buddies, club], [update(buddies, ['Ana', 'Zoé'])]), ['club: outage'])!
	assert names(a) == ['Ana', 'Zoé'] && a.state.calendar_error == 'club: outage'
	assert a.state.books.map(it.version) == ['1', ''], 'an address book that was not read is requested again'
	assert a.recipients()!.map(it.address) == ['ana@example.com', 'zoé@example.com']

	sync_books(mut a, reading([buddies, club], [update(club, ['Luc'])]), [])!
	assert names(a) == ['Ana', 'Luc', 'Zoé'] && a.state.calendar_error == ''
	sync_books(mut a, reading([buddies, club], [update(book('buddies', '2'), ['Zoé'])]), [])!
	assert names(a) == ['Luc', 'Zoé']
	assert a.state.books.map(it.version) == ['2', '1']
	sync_books(mut a, reading([club], []), [])!
	assert names(a) == ['Luc'] && a.state.books.len == 1

	// The server does not grant write access.
	a.handle('contact_acc|club/Luc')
	a.handle('btn_edit_contact')
	assert !a.state.editing_contact
	a.handle('btn_add_contact')
	assert a.state.contact_form.account_id == local_id
}

fn test_cards_are_edited_on_the_server() {
	mut a := app_with_books()!
	buddies := domain.AddressBook{
		...book('buddies', '1')
		can_edit: true
	}
	sync_books(mut a, reading([buddies], [update(buddies, ['Zoé'])]), [])!
	a.handle('btn_add_contact')
	form := a.state.contact_form
	assert form.account_id == 'acc' && form.book_id == buddies.id && form.uid != ''
	a.handle('contacts_in_local')
	assert a.state.contact_form.book_id == ''
	a.handle('contacts_in_${buddies.id}')
	a.apply_fields({
		'contact_first_name': 'Ana'
	})
	for _ in 0 .. 2 {
		a.handle('btn_save_contact')
		edit := a.take_online_edit() or { panic('expected a request') }
		assert edit.contact_before.id == '' && edit.contact.book_id == buddies.id
		assert edit.contact.vcard_uid == form.uid, 'the same at each attempt'
		a.finish_online_edit(domain.OnlineResult{}, 'outage')
	}
	a.handle('btn_cancel_contact')

	// The card changes elsewhere while it is being edited: both changes remain.
	a.handle('contact_acc|buddies/Zoé')
	a.handle('btn_edit_contact')
	a.apply_fields({
		'contact_first_name': 'Eve'
		'contact_email_0':    'new@example.com'
	})
	mut other := update(domain.AddressBook{ ...buddies, version: '2' }, ['Zoé'])
	other.contacts[0].job_title = 'Manager'
	other.contacts[0].etag = 'e2'
	other.contacts[0].emails << domain.ContactEmail{'', 'added@example.com'}
	sync_books(mut a, reading([other.book], [other]), [])!
	a.handle('btn_save_contact')
	edit := a.take_online_edit() or { panic('expected a request') }
	assert edit.contact_before.etag == 'e2'
	assert edit.contact.first_name == 'Eve' && edit.contact.job_title == 'Manager'
	assert edit.contact.emails.map(it.address) == ['added@example.com', 'new@example.com']
	a.finish_online_edit(domain.OnlineResult{ contact: edit.contact }, '')
	a.handle('refresh')
	assert !a.state.editing_contact && a.state.selected_contact()?.first_name == 'Eve'

	a.handle('btn_delete_contact')
	removal := a.take_online_edit() or { panic('expected a request') }
	assert removal.action == .delete_contact && removal.contact.etag == 'e2'
	a.finish_online_edit(domain.OnlineResult{}, '')
	a.handle('refresh')
	assert names(a) == []
}

fn test_other_address_forgets_the_contacts() {
	mut a := app_with_books()!
	buddies := book('buddies', '1')
	old := reading([buddies], [update(buddies, ['Zoé'])])
	sync_books(mut a, old, [])!
	mut account := a.state.accounts[0]
	// The calendar has no influence on it.
	account.caldav_url = 'https://calendar.example.com'
	a.save_account(account)!
	a.handle('refresh')
	assert names(a) == ['Zoé'] && a.state.books.len == 1

	account.carddav_url = 'https://other.example.com'
	a.save_account(account)!
	a.handle('refresh')
	assert names(a) == [] && a.state.books.len == 0
	// A reading started before this change is ruled out.
	sync_books(mut a, old, [])!
	assert names(a) == []
	assert a.state.accounts[0].carddav_url == 'https://other.example.com'
}

fn test_address_must_be_encrypted() {
	form := domain.AccountForm{
		email:       'me@example.com'
		host:        'smtp.example.com'
		carddav_url: 'http://cloud.example.com'
	}
	if _ := form.apply(domain.Account{ id: 'acc' }) {
		assert false
	} else {
		assert err.msg().contains('contacts') && err.msg().contains('https://')
	}
}

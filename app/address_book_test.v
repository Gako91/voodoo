module app

import domain

fn app_with_books() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email:       'moi@example.com'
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
		username:   'moi@example.com'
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
	amis, club := book('amis', '1'), book('club', '1')
	// Le carnet « club » n'a pas pu être lu.
	sync_books(mut a, reading([amis, club], [update(amis, ['Ana', 'Zoé'])]), ['club : panne'])!
	assert names(a) == ['Ana', 'Zoé'] && a.state.calendar_error == 'club : panne'
	assert a.state.books.map(it.version) == ['1', ''], 'un carnet non lu sera redemandé'
	assert a.recipients()!.map(it.address) == ['ana@example.com', 'zoé@example.com']

	sync_books(mut a, reading([amis, club], [update(club, ['Luc'])]), [])!
	assert names(a) == ['Ana', 'Luc', 'Zoé'] && a.state.calendar_error == ''
	sync_books(mut a, reading([amis, club], [update(book('amis', '2'), ['Zoé'])]), [])!
	assert names(a) == ['Luc', 'Zoé']
	assert a.state.books.map(it.version) == ['2', '1']
	sync_books(mut a, reading([club], []), [])!
	assert names(a) == ['Luc'] && a.state.books.len == 1

	// Le serveur n'accorde pas l'écriture.
	a.handle('contact_acc|club/Luc')
	a.handle('btn_edit_contact')
	assert !a.state.editing_contact
	a.handle('btn_add_contact')
	assert a.state.contact_form.account_id == local_id
}

fn test_cards_are_edited_on_the_server() {
	mut a := app_with_books()!
	amis := domain.AddressBook{
		...book('amis', '1')
		can_edit: true
	}
	sync_books(mut a, reading([amis], [update(amis, ['Zoé'])]), [])!
	a.handle('btn_add_contact')
	form := a.state.contact_form
	assert form.account_id == 'acc' && form.book_id == amis.id && form.uid != ''
	a.handle('contacts_in_local')
	assert a.state.contact_form.book_id == ''
	a.handle('contacts_in_${amis.id}')
	a.apply_fields({
		'contact_first_name': 'Ana'
	})
	for _ in 0 .. 2 {
		a.handle('btn_save_contact')
		edit := a.take_online_edit() or { panic('envoi attendu') }
		assert edit.contact_before.id == '' && edit.contact.book_id == amis.id
		assert edit.contact.vcard_uid == form.uid, 'le même à chaque essai'
		a.finish_online_edit(domain.OnlineResult{}, 'panne')
	}
	a.handle('btn_cancel_contact')

	// La fiche change ailleurs pendant la saisie : les deux changements restent.
	a.handle('contact_acc|amis/Zoé')
	a.handle('btn_edit_contact')
	a.apply_fields({
		'contact_first_name': 'Eve'
		'contact_email_0':    'nouvelle@example.com'
	})
	mut other := update(domain.AddressBook{ ...amis, version: '2' }, ['Zoé'])
	other.contacts[0].job_title = 'Gérante'
	other.contacts[0].etag = 'e2'
	other.contacts[0].emails << domain.ContactEmail{'', 'ajout@example.com'}
	sync_books(mut a, reading([other.book], [other]), [])!
	a.handle('btn_save_contact')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.contact_before.etag == 'e2'
	assert edit.contact.first_name == 'Eve' && edit.contact.job_title == 'Gérante'
	assert edit.contact.emails.map(it.address) == ['ajout@example.com', 'nouvelle@example.com']
	a.finish_online_edit(domain.OnlineResult{ contact: edit.contact }, '')
	a.handle('refresh')
	assert !a.state.editing_contact && a.state.selected_contact()?.first_name == 'Eve'

	a.handle('btn_delete_contact')
	removal := a.take_online_edit() or { panic('envoi attendu') }
	assert removal.action == .delete_contact && removal.contact.etag == 'e2'
	a.finish_online_edit(domain.OnlineResult{}, '')
	a.handle('refresh')
	assert names(a) == []
}

fn test_other_address_forgets_the_contacts() {
	mut a := app_with_books()!
	amis := book('amis', '1')
	old := reading([amis], [update(amis, ['Zoé'])])
	sync_books(mut a, old, [])!
	mut account := a.state.accounts[0]
	// L'agenda n'y change rien.
	account.caldav_url = 'https://agenda.example.com'
	a.save_account(account)!
	a.handle('refresh')
	assert names(a) == ['Zoé'] && a.state.books.len == 1

	account.carddav_url = 'https://autre.example.com'
	a.save_account(account)!
	a.handle('refresh')
	assert names(a) == [] && a.state.books.len == 0
	// Une lecture commencée avant ce changement est écartée.
	sync_books(mut a, old, [])!
	assert names(a) == []
	assert a.state.accounts[0].carddav_url == 'https://autre.example.com'
}

fn test_address_must_be_encrypted() {
	form := domain.AccountForm{
		email:       'moi@example.com'
		host:        'smtp.example.com'
		carddav_url: 'http://cloud.example.com'
	}
	if _ := form.apply(domain.Account{ id: 'acc' }) {
		assert false
	} else {
		assert err.msg().contains('des contacts') && err.msg().contains('https://')
	}
}

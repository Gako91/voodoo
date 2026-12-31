module app

import domain
import storage

fn mail_app(senders []domain.EmailAddress) !App {
	mut a := new_application(':memory:')!
	a.save_account(domain.Account{
		id:            'o'
		email_address: 'moi@outlook.fr'
		provider:      .microsoft
		caldav_url:    'https://graph.microsoft.com/v1.0/me'
	})!
	a.save_account(domain.Account{ id: 'l', email_address: 'moi@x.fr' })!
	mut folders := storage.new_folder_repository(&a.db)
	mut mails := storage.new_mail_repository(&a.db)
	for account in ['o', 'l'] {
		folders.save_folder(domain.Folder{ id: account, account_id: account, folder_type: .inbox })!
		for i, sender in senders {
			mails.save_email(domain.Email{
				id:         '${account}${i}'
				account_id: account
				folder_id:  account
				from:       sender
			})!
		}
	}
	a.reload_folders()!
	a.handle('folder_l')
	return a
}

fn contacts(mut a App) ![]domain.Contact {
	mut repo := storage.new_contact_repository(&a.db)
	return repo.list_all()!
}

fn test_sender_is_added_once() {
	mut a := mail_app([domain.EmailAddress{'Marie  Lambert', 'Marie@x.fr'},
		domain.EmailAddress{'Marie', 'marie@X.fr'}, domain.EmailAddress{'Moi', 'MOI@x.fr'},
		domain.EmailAddress{'Liste', ''}])!
	defer {
		a.close()
	}
	a.handle('add_sender_l0')
	assert a.state.current_view == .mail && a.state.status_message == 'Contact ajouté : Marie Lambert'
	assert 'marie@x.fr' in a.state.known_addresses
	for id in ['l0', 'l1', 'l2', 'l3', 'inconnu'] {
		a.handle('add_sender_${id}')
	}
	found := contacts(mut a)!
	assert found.len == 1
	assert found[0].first_name == 'Marie' && found[0].last_name == 'Lambert'
	assert found[0].account_id == local_id && found[0].emails[0].address == 'Marie@x.fr'
}

fn test_outlook_sender_goes_to_its_account() {
	mut a := mail_app([domain.EmailAddress{'Marie Lambert', 'marie@x.fr'}])!
	defer {
		a.close()
	}
	// Une fiche en cours de saisie n'est jamais perdue.
	a.handle('nav_contacts')
	a.handle('btn_add_contact')
	a.apply_fields({
		'contact_first_name': 'Ana'
	})
	a.handle('add_sender_o0')
	assert !a.state.is_saving_online() && a.state.contact_form.first_name == 'Ana'
	a.handle('btn_cancel_contact')

	a.handle('nav_mail')
	a.handle('add_sender_o0')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.action == .save_contact && edit.contact.account_id == 'o'
	assert edit.contact_before.id == '' && edit.contact.id == ''
	assert contacts(mut a)!.len == 0, 'rien avant la réponse du serveur'
	a.finish_online_edit(domain.OnlineResult{ contact: domain.Contact{ ...edit.contact, id: 'o|1' } },
		'')
	a.handle('refresh')
	assert a.state.current_view == .mail && 'marie@x.fr' in a.state.known_addresses
}

fn test_sender_goes_to_the_address_book_of_its_account() {
	mut a := mail_app([domain.EmailAddress{'Marie Lambert', 'marie@x.fr'}])!
	defer {
		a.close()
	}
	mut repo := storage.new_contact_repository(&a.db)
	repo.apply_books(domain.BooksSnapshot{
		account_id: 'l'
		books:      [
			domain.AddressBook{ id: 'l|a', account_id: 'l', name: 'A' },
			domain.AddressBook{ id: 'l|b', account_id: 'l', name: 'B', can_edit: true },
		]
	})!
	mut account := a.state.account('l') or { panic('compte absent') }
	account.carddav_url = 'https://cloud.example.com'
	mut accounts := storage.new_account_repository(&a.db)
	accounts.save_account(account)!
	a.reload_accounts()!
	a.handle('add_sender_l0')
	edit := a.take_online_edit() or { panic('envoi attendu') }
	assert edit.contact.book_id == 'l|b' && edit.contact.account_id == 'l'
	assert edit.contact.vcard_uid != ''
}

fn test_names_are_split() {
	for name, expected in {
		'Marie Lambert':       'Marie|Lambert'
		'Lambert, Marie Anne': 'Marie Anne|Lambert'
		'"Zoé"':               'Zoé|'
		'zoe@x.fr':            '|'
		'':                    '|'
		'Jean de La Tour':     'Jean|de La Tour'
	} {
		c := domain.new_sender_contact(domain.EmailAddress{name, 'zoe@x.fr'})
		assert '${c.first_name}|${c.last_name}' == expected
	}
}

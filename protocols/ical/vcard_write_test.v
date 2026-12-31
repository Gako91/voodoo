module ical

import domain

const phone_card = 'BEGIN:VCARD\r\nVERSION:3.0\r\nPRODID:-//Apple Inc.//iOS//EN\r\nN:Martin;Zoé;Anne,Lou;Dr;\r\nFN:Dr Zoé Martin\r\nORG:Café;Salle\\; bar\r\nitem1.EMAIL;type=INTERNET;type=pref:zoe@example.com\r\nitem1.X-ABLabel:Club\r\nEMAIL;type=INTERNET;type=HOME:maison@example.com\r\nTEL;VALUE=uri;TYPE="voice,cell":tel:+33-6\r\nPHOTO;ENCODING=b;TYPE=JPEG:AAAA\r\n BBBB\r\nX-SOCIALPROFILE:x:y\r\nEND:VCARD\r\n'

fn read(card string) domain.Contact {
	return read_contact(card) or { panic('fiche illisible') }
}

fn edited(change fn (mut c domain.Contact)) !string {
	before := read(phone_card)
	mut after := domain.Contact{
		...before
		emails:        before.emails.clone()
		phone_numbers: before.phone_numbers.clone()
	}
	change(mut after)
	card := edit_card(phone_card, before, after)!
	assert read(card) == after, card
	assert card.contains('\r\n BBBB\r\n') && card.contains('X-SOCIALPROFILE:x:y')
	return card
}

fn test_untouched_card_stays_identical() {
	contact := read(phone_card)
	assert edit_card(phone_card, contact, contact)! == phone_card
}

fn test_only_changed_lines_are_written() {
	card := edited(fn (mut c domain.Contact) {
		c.first_name = 'Zoé; Eve'
		c.organization = 'Thé, etc.'
		c.notes = 'a\nb'
	})!
	assert card.contains('\r\nN:Martin;Zoé\\; Eve;Anne,Lou;Dr;\r\n')
	assert card.contains('\r\nFN:Zoé\\; Eve Martin\r\n')
	assert card.contains('\r\nORG:Thé\\, etc.;Salle\\; bar\r\n')
	assert card.contains('\r\nNOTE:a\\nb\r\n') && card.contains('\r\nREV:')
	assert card.contains('item1.EMAIL;type=INTERNET;type=pref:zoe@example.com')
	assert card.contains('TEL;VALUE=uri;TYPE="voice,cell":tel:+33-6')
}

fn test_addresses_and_numbers() {
	mut card := edited(fn (mut c domain.Contact) {
		c.emails[0].address = 'z@example.com'
		c.phone_numbers[0].number = '06'
	})!
	assert card.contains('\r\nitem1.EMAIL;type=INTERNET;type=pref:z@example.com\r\nitem1.X-ABLabel:Club\r\n')
	assert card.contains('\r\nTEL;TYPE="voice,cell":06\r\n'), 'ce n’est plus un lien'

	card = edited(fn (mut c domain.Contact) {
		c.emails[0].label = 'Travail'
		c.emails[1].label = 'Vacances'
		c.phone_numbers[0].label = 'Domicile'
	})!
	assert !card.contains('Club')
	assert card.contains('item1.EMAIL;TYPE=INTERNET;TYPE=pref;TYPE=WORK:zoe@example.com')
	assert card.contains('item2.EMAIL;TYPE=INTERNET:maison@example.com')
	assert card.contains('item2.X-ABLabel:Vacances')
	assert card.contains('TEL;VALUE=uri;TYPE=voice;TYPE=HOME:tel:+33-6')

	card = edited(fn (mut c domain.Contact) {
		c.emails = [c.emails[1], domain.ContactEmail{'', 'n@example.com'}]
		c.phone_numbers << domain.PhoneNumber{'Fax', '07'}
		c.phone_numbers << domain.PhoneNumber{'Bateau', '08'}
	})!
	assert !card.contains('item1.EMAIL') && !card.contains('Club')
	assert card.contains('\r\nEMAIL:n@example.com\r\n') && card.contains('\r\nTEL;TYPE=FAX:07\r\n')
}

fn test_new_card() {
	contact := domain.Contact{
		first_name:    'Zoé'
		last_name:     'Martin'
		organization:  'Café'
		job_title:     'Gérante'
		notes:         'Un texte assez long pour être replié : ${'é'.repeat(60)}'
		vcard_uid:     'u1'
		emails:        [domain.ContactEmail{'Club', 'a@x.fr'}, domain.ContactEmail{'Piano', 'b@x.fr'}]
		phone_numbers: [domain.PhoneNumber{'Mobile', '06'}]
	}
	card := new_card(contact)
	assert read(card) == contact, card
	assert card.split('\r\n').all(it.len <= 75)
	// Sans nom, l'adresse ne doit pas revenir comme nom.
	nameless := domain.Contact{
		vcard_uid: 'u2'
		emails:    [domain.ContactEmail{'', 'a@x.fr'}]
	}
	assert read(new_card(nameless)) == nameless
	assert new_card(nameless).contains('\r\nFN:a@x.fr\r\n')
}

fn test_unreadable_cards_are_refused() {
	for source in ['', 'BEGIN:VCARD\nFN:x', 'BEGIN:VCARD\nVERSION:2.1\nFN:x\nEND:VCARD'] {
		if _ := edit_card(source, domain.Contact{}, domain.Contact{ first_name: 'a' }) {
			assert false, source
		}
	}
}

fn test_large_photo_is_handled_quickly() {
	photo := '\r\n ' + 'A'.repeat(74)
	source := phone_card.replace('\r\n BBBB', photo.repeat(40_000))
	before := read(source)
	card := edit_card(source, before, domain.Contact{ ...before, job_title: 'Chef' })!
	assert card.contains(photo.repeat(40_000)) && card.contains('TITLE:Chef')
}

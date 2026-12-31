module domain

import time

// Seules catégories de numéros qu'Outlook connaisse.
pub const phone_mobile = 'Mobile'
pub const phone_work = 'Travail'
pub const phone_home = 'Domicile'

pub struct PhoneNumber {
pub mut:
	label  string
	number string
}

pub struct ContactEmail {
pub mut:
	label   string
	address string
}

pub struct Address {
pub mut:
	label       string
	street      string
	city        string
	state       string
	postal_code string
	country     string
}

pub struct Contact {
pub mut:
	id            string
	account_id    string
	book_id       string // carnet CardDAV, vide pour les autres contacts
	etag          string // change avec la fiche CardDAV
	first_name    string
	last_name     string
	middle_name   string
	nickname      string
	organization  string
	job_title     string
	emails        []ContactEmail
	phone_numbers []PhoneNumber
	addresses     []Address
	notes         string
	avatar_url    string
	vcard_uid     string
	created_at    time.Time
	updated_at    time.Time
}

// new_sender_contact prépare la fiche d'un expéditeur. Le nom affiché s'écrit
// « Prénom Nom » ou « Nom, Prénom ».
pub fn new_sender_contact(person EmailAddress) Contact {
	name := person.name.fields().join(' ').trim(' "\'')
	mut first, mut last := '', ''
	if name.contains('@') {
		// L'adresse répétée n'est pas un nom.
	} else if name.count(',') == 1 {
		last, first = name.all_before(',').trim_space(), name.all_after(',').trim_space()
	} else if name.contains(' ') {
		first, last = name.all_before(' '), name.all_after_first(' ')
	} else {
		first = name
	}
	return Contact{
		first_name: first
		last_name:  last
		emails:     [ContactEmail{
			address: person.address
		}]
		created_at: time.now()
		updated_at: time.now()
	}
}

pub fn (c Contact) full_name() string {
	if c.first_name == '' && c.last_name == '' {
		if c.organization != '' {
			return c.organization
		}
		return if c.emails.len > 0 { c.emails[0].address } else { 'Sans nom' }
	}
	if c.first_name == '' {
		return c.last_name
	}
	if c.last_name == '' {
		return c.first_name
	}
	return '${c.first_name} ${c.last_name}'
}

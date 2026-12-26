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

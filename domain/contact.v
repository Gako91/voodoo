module domain

import i18n
import time

// Labels are stored in English and translated on display; any other label is the
// user's own text. Outlook only knows the first three for phone numbers.
pub const phone_mobile = i18n.mark('Mobile')
pub const phone_work = i18n.mark('Work')
pub const phone_home = i18n.mark('Home')
pub const label_fax = i18n.mark('Fax')
pub const label_other = i18n.mark('Other')

const known_labels = [phone_mobile, phone_work, phone_home, label_fax, label_other]

// shown_label translates a known label.
pub fn shown_label(label string) string {
	return if label in known_labels { i18n.tr(label) } else { label }
}

// stored_label finds the known label behind what the user typed.
pub fn stored_label(typed string) string {
	text := typed.trim_space()
	for label in known_labels {
		if text.to_lower() in [label.to_lower(), i18n.tr(label).to_lower()] {
			return label
		}
	}
	return text
}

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
	book_id       string // CardDAV address book, empty for other contacts
	etag          string // changes with the CardDAV card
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

// new_sender_contact prepares a contact for a sender. The display name is written
// "First Last" or "Last, First".
pub fn new_sender_contact(person EmailAddress) Contact {
	name := person.name.fields().join(' ').trim(' "\'')
	mut first, mut last := '', ''
	if name.contains('@') {
		// The address repeated is not a name.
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
		return if c.emails.len > 0 { c.emails[0].address } else { i18n.tr('No name') }
	}
	if c.first_name == '' {
		return c.last_name
	}
	if c.last_name == '' {
		return c.first_name
	}
	return '${c.first_name} ${c.last_name}'
}

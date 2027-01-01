module domain

import i18n
import net.mail
import time

// ContactForm holds what was typed for a contact. `id` is empty for a new one.
pub struct ContactForm {
pub mut:
	id           string
	account_id   string
	book_id      string // chosen CardDAV address book
	uid          string // identifier of a new contact, kept from one attempt to the next
	first_name   string
	last_name    string
	organization string
	job_title    string
	notes        string
	emails       []ContactEmail = [ContactEmail{}]
	phones       []PhoneNumber  = [PhoneNumber{}]
}

pub fn new_contact_form(c Contact) ContactForm {
	return ContactForm{
		id:           c.id
		account_id:   c.account_id
		book_id:      c.book_id
		uid:          c.vcard_uid
		first_name:   c.first_name
		last_name:    c.last_name
		organization: c.organization
		job_title:    c.job_title
		notes:        c.notes
		emails:       if c.emails.len > 0 { c.emails.clone() } else { [ContactEmail{}] }
		phones:       if c.phone_numbers.len > 0 {
			c.phone_numbers.clone()
		} else {
			[PhoneNumber{}]
		}
	}
}

// rebase applies to the current version `now` what the user changed since `start`,
// without undoing what changed elsewhere while they were typing.
pub fn (f ContactForm) rebase(start ContactForm, now ContactForm) ContactForm {
	return ContactForm{
		...now
		first_name:   if f.first_name != start.first_name { f.first_name } else { now.first_name }
		last_name:    if f.last_name != start.last_name { f.last_name } else { now.last_name }
		organization: if f.organization != start.organization {
			f.organization
		} else {
			now.organization
		}
		job_title:    if f.job_title != start.job_title { f.job_title } else { now.job_title }
		notes:        if f.notes != start.notes { f.notes } else { now.notes }
		emails:       merge(f.emails, start.emails, now.emails)
		phones:       merge(f.phones, start.phones, now.phones)
	}
}

// merge removes from and adds to `now` what the user removed from and added to `start`.
fn merge[T](typed []T, start []T, now []T) []T {
	if now == start {
		return typed
	}
	mut out := now.filter(it in typed || it !in start)
	out << typed.filter(it !in start && it !in now)
	return out
}

// apply updates the `base` contact: what the form does not show (postal
// addresses, nickname...) is kept.
pub fn (f ContactForm) apply(base Contact) !Contact {
	mut emails := []ContactEmail{}
	for e in f.emails {
		if e.address.trim_space() == '' {
			continue
		}
		parsed := mail.parse_address(e.address) or {
			return error(i18n.tr('Invalid email address: {0}', e.address))
		}
		emails << ContactEmail{
			label:   stored_label(e.label)
			address: parsed.address
		}
	}
	mut phones := []PhoneNumber{}
	for p in f.phones {
		if p.number.trim_space() != '' {
			phones << PhoneNumber{
				label:  stored_label(p.label)
				number: p.number.trim_space()
			}
		}
	}
	contact := Contact{
		...base
		first_name:    f.first_name.trim_space()
		last_name:     f.last_name.trim_space()
		organization:  f.organization.trim_space()
		job_title:     f.job_title.trim_space()
		notes:         f.notes
		emails:        emails
		phone_numbers: phones
		updated_at:    time.now()
	}
	if contact.first_name == '' && contact.last_name == '' && contact.organization == ''
		&& emails.len == 0 {
		return error(i18n.tr('Enter a name, a company or an email address'))
	}
	return contact
}

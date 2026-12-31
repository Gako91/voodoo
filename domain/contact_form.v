module domain

import net.mail
import time

// ContactForm contient la saisie d'une fiche. `id` est vide pour un nouveau contact.
pub struct ContactForm {
pub mut:
	id           string
	account_id   string
	book_id      string // carnet CardDAV choisi
	uid          string // identifiant d'une nouvelle fiche, gardé d'un essai à l'autre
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

// rebase applique à la version actuelle `now` ce que l'utilisateur a changé depuis
// `start`, sans annuler ce qui a changé ailleurs pendant la saisie.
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

// merge retire et ajoute à `now` ce que la saisie a retiré et ajouté à `start`.
fn merge[T](typed []T, start []T, now []T) []T {
	if now == start {
		return typed
	}
	mut out := now.filter(it in typed || it !in start)
	out << typed.filter(it !in start && it !in now)
	return out
}

// apply met à jour le contact `base` : ce que le formulaire ne montre pas
// (adresses postales, surnom...) est conservé.
pub fn (f ContactForm) apply(base Contact) !Contact {
	mut emails := []ContactEmail{}
	for e in f.emails {
		if e.address.trim_space() == '' {
			continue
		}
		parsed := mail.parse_address(e.address) or {
			return error('Adresse e-mail invalide : ${e.address}')
		}
		emails << ContactEmail{
			label:   e.label.trim_space()
			address: parsed.address
		}
	}
	mut phones := []PhoneNumber{}
	for p in f.phones {
		if p.number.trim_space() != '' {
			phones << PhoneNumber{
				label:  p.label.trim_space()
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
		return error('Indiquez un nom, une société ou une adresse e-mail')
	}
	return contact
}

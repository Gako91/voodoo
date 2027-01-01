module storage

import db.sqlite
import domain
import i18n
import time

const contact_columns = 'id, account_id, first_name, last_name, middle_name, nickname, organization, job_title, notes, avatar_url, vcard_uid, created_at, updated_at, book_id, etag'
const contact_detail_tables = ['contact_emails', 'contact_phones', 'contact_addresses']

pub struct ContactRepository {
pub mut:
	db_contact &Database
}

pub fn new_contact_repository(dbref &Database) ContactRepository {
	return ContactRepository{
		db_contact: dbref
	}
}

pub fn (mut r ContactRepository) get_contact(id string) !domain.Contact {
	rows := r.db_contact.db.exec_param('SELECT ${contact_columns} FROM contacts WHERE id = ?;',
		id)!
	if rows.len == 0 {
		return error(i18n.tr('Contact not found with id: {0}', id))
	}
	return r.contact_from_row(rows[0])!
}

pub fn (mut r ContactRepository) list_contacts(account_id string) ![]domain.Contact {
	rows := r.db_contact.db.exec_param('SELECT ${contact_columns} FROM contacts WHERE account_id = ? ORDER BY last_name, first_name;',
		account_id)!
	return r.contacts_from_rows(rows)!
}

// list_all returns the contacts of this computer and those of online accounts.
pub fn (mut r ContactRepository) list_all() ![]domain.Contact {
	rows := r.db_contact.db.exec('SELECT ${contact_columns} FROM contacts ORDER BY last_name, first_name;')!
	return r.contacts_from_rows(rows)!
}

// list_addresses returns each email address only once, with the name or the company
// of its contact.
pub fn (mut r ContactRepository) list_addresses() ![]domain.EmailAddress {
	rows := r.db_contact.db.exec("SELECT trim(coalesce(c.first_name, '') || ' ' || coalesce(c.last_name, '')), coalesce(c.organization, ''), e.address FROM contact_emails e JOIN contacts c ON c.id = e.contact_id WHERE e.address <> '' ORDER BY c.last_name, c.first_name, e.position;")!
	mut taken := map[string]bool{}
	mut list := []domain.EmailAddress{}
	for row in rows {
		key := row.vals[2].to_lower()
		if key in taken {
			continue
		}
		taken[key] = true
		list << domain.EmailAddress{
			name:    if row.vals[0] == '' { row.vals[1] } else { row.vals[0] }
			address: row.vals[2]
		}
	}
	return list
}

// known_addresses returns the email addresses of all contacts, in lower case.
pub fn (mut r ContactRepository) known_addresses() !map[string]bool {
	rows := r.db_contact.db.exec('SELECT DISTINCT lower(address) FROM contact_emails;')!
	mut known := map[string]bool{}
	for row in rows {
		known[row.vals[0]] = true
	}
	return known
}

// replace_contacts saves the contacts read from a server, all or nothing.
pub fn (mut r ContactRepository) replace_contacts(account_id string, contacts []domain.Contact) ! {
	old := r.list_contacts(account_id)!
	r.db_contact.transaction('replace_contacts', fn [mut r, old, contacts] () ! {
		r.swap_contacts(old, contacts)!
	})!
}

// swap_contacts only writes the contacts that differ.
fn (mut r ContactRepository) swap_contacts(old []domain.Contact, contacts []domain.Contact) ! {
	mut known := map[string]domain.Contact{}
	for contact in old {
		known[contact.id] = contact
	}
	for contact in contacts {
		// The dates only tell when the contact was saved locally.
		same := known[contact.id] or { domain.Contact{} }
		if domain.Contact{ ...same, created_at: contact.created_at, updated_at: contact.updated_at } != contact {
			r.write_contact(contact)!
		}
		known.delete(contact.id)
	}
	for id, _ in known {
		r.remove_contact(id)!
	}
}

fn (mut r ContactRepository) contacts_from_rows(rows []sqlite.Row) ![]domain.Contact {
	mut contacts := []domain.Contact{cap: rows.len}
	for row in rows {
		contacts << r.contact_from_row(row)!
	}
	return contacts
}

fn (mut r ContactRepository) contact_from_row(row sqlite.Row) !domain.Contact {
	id := row.vals[0]
	mut contact := domain.Contact{
		id:           id
		account_id:   row.vals[1]
		first_name:   row.vals[2]
		last_name:    row.vals[3]
		middle_name:  row.vals[4]
		nickname:     row.vals[5]
		organization: row.vals[6]
		job_title:    row.vals[7]
		notes:        row.vals[8]
		avatar_url:   row.vals[9]
		vcard_uid:    row.vals[10]
		created_at:   time.parse_iso8601(row.vals[11]) or { time.now() }
		updated_at:   time.parse_iso8601(row.vals[12]) or { time.now() }
		book_id:      row.vals[13]
		etag:         row.vals[14]
	}
	for e in r.db_contact.db.exec_param('SELECT label, address FROM contact_emails WHERE contact_id = ? ORDER BY position;',
		id)! {
		contact.emails << domain.ContactEmail{
			label:   e.vals[0]
			address: e.vals[1]
		}
	}
	for p in r.db_contact.db.exec_param('SELECT label, number FROM contact_phones WHERE contact_id = ? ORDER BY position;',
		id)! {
		contact.phone_numbers << domain.PhoneNumber{
			label:  p.vals[0]
			number: p.vals[1]
		}
	}
	for a in r.db_contact.db.exec_param('SELECT label, street, city, state, postal_code, country FROM contact_addresses WHERE contact_id = ? ORDER BY position;',
		id)! {
		contact.addresses << domain.Address{
			label:       a.vals[0]
			street:      a.vals[1]
			city:        a.vals[2]
			state:       a.vals[3]
			postal_code: a.vals[4]
			country:     a.vals[5]
		}
	}
	return contact
}

// save_contact creates or replaces the contact and its details, all or nothing.
pub fn (mut r ContactRepository) save_contact(contact domain.Contact) ! {
	if contact.id == '' {
		return error(i18n.tr('Contact without an identifier'))
	}
	r.db_contact.db.savepoint('save_contact')!
	r.write_contact(contact) or {
		r.undo('save_contact')
		return err
	}
	r.db_contact.db.release_savepoint('save_contact')!
}

fn (mut r ContactRepository) write_contact(contact domain.Contact) ! {
	r.db_contact.db.exec_param_many('INSERT OR REPLACE INTO contacts (${contact_columns}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);', [
		contact.id,
		contact.account_id,
		contact.first_name,
		contact.last_name,
		contact.middle_name,
		contact.nickname,
		contact.organization,
		contact.job_title,
		contact.notes,
		contact.avatar_url,
		contact.vcard_uid,
		contact.created_at.format_ss(),
		contact.updated_at.format_ss(),
		contact.book_id,
		contact.etag,
	])!
	r.delete_details(contact.id)!
	for i, e in contact.emails {
		r.db_contact.db.exec_param_many('INSERT INTO contact_emails (contact_id, position, label, address) VALUES (?, ?, ?, ?);', [
			contact.id,
			i.str(),
			e.label,
			e.address,
		])!
	}
	for i, p in contact.phone_numbers {
		r.db_contact.db.exec_param_many('INSERT INTO contact_phones (contact_id, position, label, number) VALUES (?, ?, ?, ?);', [
			contact.id,
			i.str(),
			p.label,
			p.number,
		])!
	}
	for i, a in contact.addresses {
		r.db_contact.db.exec_param_many('INSERT INTO contact_addresses (contact_id, position, label, street, city, state, postal_code, country) VALUES (?, ?, ?, ?, ?, ?, ?, ?);', [
			contact.id,
			i.str(),
			a.label,
			a.street,
			a.city,
			a.state,
			a.postal_code,
			a.country,
		])!
	}
}

pub fn (mut r ContactRepository) delete_contact(id string) ! {
	r.db_contact.db.savepoint('delete_contact')!
	r.remove_contact(id) or {
		r.undo('delete_contact')
		return err
	}
	r.db_contact.db.release_savepoint('delete_contact')!
}

fn (mut r ContactRepository) remove_contact(id string) ! {
	r.delete_details(id)!
	r.db_contact.db.exec_param('DELETE FROM contacts WHERE id = ?;', id)!
}

fn (mut r ContactRepository) delete_details(id string) ! {
	for table in contact_detail_tables {
		r.db_contact.db.exec_param('DELETE FROM ${table} WHERE contact_id = ?;', id)!
	}
}

fn (mut r ContactRepository) undo(savepoint string) {
	r.db_contact.db.rollback_to(savepoint) or {}
	r.db_contact.db.release_savepoint(savepoint) or {}
}

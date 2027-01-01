module storage

import domain

pub fn (mut r ContactRepository) list_books() ![]domain.AddressBook {
	rows := r.db_contact.db.exec('SELECT id, account_id, name, version, can_edit FROM address_books ORDER BY name;')!
	return rows.map(domain.AddressBook{
		id:         it.vals[0]
		account_id: it.vals[1]
		name:       it.vals[2]
		version:    it.vals[3]
		can_edit:   it.vals[4] == '1'
	})
}

// apply_books stores an account's address books as the server returned them.
pub fn (mut r ContactRepository) apply_books(snapshot domain.BooksSnapshot) ! {
	r.db_contact.transaction('apply_books', fn [mut r, snapshot] () ! {
		mut versions := map[string]string{}
		for old in r.list_books()! {
			if old.account_id != snapshot.account_id {
				continue
			}
			versions[old.id] = old.version
			if !snapshot.books.any(it.id == old.id) {
				r.swap_contacts(r.book_contacts(old.id)!, [])!
				r.db_contact.db.exec_param('DELETE FROM address_books WHERE id = ?;', old.id)!
			}
		}
		for update in snapshot.updates {
			r.swap_contacts(r.book_contacts(update.book.id)!, update.contacts)!
			versions[update.book.id] = update.book.version
		}
		for book in snapshot.books {
			// A book that was not read again keeps its version: it will be next time.
			r.db_contact.db.exec_param_many('INSERT OR REPLACE INTO address_books (id, account_id, name, version, can_edit) VALUES (?, ?, ?, ?, ?);', [
				book.id,
				book.account_id,
				book.name,
				versions[book.id],
				flag(book.can_edit),
			])!
		}
	})!
}

// delete_account_contacts forgets the local copy of an account's contacts.
pub fn (mut r ContactRepository) delete_account_contacts(account_id string) ! {
	r.replace_contacts(account_id, [])!
	r.db_contact.db.exec_param('DELETE FROM address_books WHERE account_id = ?;', account_id)!
}

fn (mut r ContactRepository) book_contacts(book_id string) ![]domain.Contact {
	rows := r.db_contact.db.exec_param('SELECT ${contact_columns} FROM contacts WHERE book_id = ?;',
		book_id)!
	return r.contacts_from_rows(rows)!
}

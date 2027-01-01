module storage

import db.sqlite
import domain
import os
import time

fn sample_contact() domain.Contact {
	stamp := time.parse('2024-01-02 03:04:05') or { panic(err) }
	return domain.Contact{
		id:            'c1'
		account_id:    'acc'
		first_name:    'Zoé'
		last_name:     "L'Hôte"
		nickname:      'Zo'
		emails:        [
			domain.ContactEmail{ label: 'work', address: 'z@example.com' },
			domain.ContactEmail{ label: 'personal', address: 'zoe@example.com' },
		]
		phone_numbers: [domain.PhoneNumber{ label: 'mobile', number: '0600000000' }]
		addresses:     [domain.Address{ label: 'home', city: 'Lyon', country: 'France' }]
		created_at:    stamp
		updated_at:    stamp
	}
}

fn test_contact_round_trip_update_and_delete() {
	mut database := open_database(':memory:')!
	defer {
		database.close()
	}
	mut repo := new_contact_repository(&database)
	mut contact := sample_contact()
	repo.save_contact(contact)!
	assert repo.get_contact('c1')! == contact

	contact.nickname = 'Zozo'
	contact.emails = [contact.emails[1]]
	repo.save_contact(contact)!
	assert repo.list_contacts('acc')! == [contact]
	assert repo.list_contacts('other')!.len == 0

	repo.delete_contact('c1')!
	assert repo.list_contacts('acc')!.len == 0
	assert database.db.q_int('SELECT count(*) FROM contact_emails')! == 0
}

fn test_failed_save_changes_nothing() {
	mut database := open_database(':memory:')!
	defer {
		database.close()
	}
	mut repo := new_contact_repository(&database)
	contact := sample_contact()
	repo.save_contact(contact)!
	database.db.exec("CREATE TRIGGER refusal BEFORE INSERT ON contact_addresses BEGIN SELECT RAISE(ABORT, 'refused'); END;")!
	mut changed := contact
	changed.first_name = 'Other'
	if _ := repo.save_contact(changed) {
		assert false
	}
	assert repo.get_contact('c1')! == contact
}

fn test_old_database_is_migrated() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_migration_${os.getpid()}.db')
	defer {
		os.rm(path) or {}
	}
	mut old := sqlite.connect(path)!
	old.exec('CREATE TABLE contacts (id TEXT PRIMARY KEY, account_id TEXT, first_name TEXT, last_name TEXT, middle_name TEXT, organization TEXT, job_title TEXT, notes TEXT, avatar_url TEXT, vcard_uid TEXT, created_at TEXT, updated_at TEXT);')!
	old.exec("INSERT INTO contacts VALUES ('v', 'acc', 'Old', '', '', '', '', '', '', '', '', '');")!
	old.close()!

	mut database := open_database(path)!
	defer {
		database.close()
	}
	mut repo := new_contact_repository(&database)
	assert repo.get_contact('v')!.first_name == 'Old'
	repo.save_contact(sample_contact())!
	assert repo.list_contacts('acc')!.len == 2
}

fn test_addresses_are_listed_once_with_a_name() {
	mut db := open_database(':memory:')!
	defer {
		db.close()
	}
	mut repo := new_contact_repository(&db)
	for i, c in [['Zoé', 'Été', 'North', 'zoe@x.fr'], ['', '', 'Workshop', 'info@x.fr'],
		['Other', 'Zoé', '', 'ZOE@x.fr'], ['', '', '', 'single@x.fr'], ['No', 'Address', '', '']] {
		repo.save_contact(domain.Contact{
			id:           '${i}'
			first_name:   c[0]
			last_name:    c[1]
			organization: c[2]
			emails:       [domain.ContactEmail{
				address: c[3]
			}]
		})!
	}
	mut found := repo.list_addresses()!.filter(it.address.to_lower() != 'zoe@x.fr')
	found.sort(a.address < b.address)
	assert found == [domain.EmailAddress{'Workshop', 'info@x.fr'},
		domain.EmailAddress{'', 'single@x.fr'}]
	assert repo.list_addresses()!.len == 3
}

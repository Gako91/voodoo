module storage

import domain
import time

fn message(uid int, subject string, body string) domain.Email {
	return domain.Email{
		id:         'f#${uid}'
		uid:        u32(uid)
		folder_id:  'f'
		subject:    subject
		from:       domain.EmailAddress{'Zoé Martin', 'zoe@example.com'}
		to:         [domain.EmailAddress{'Équipe "North"', 'north@example.com'}]
		body_text:  body
		date:       time.unix(1_700_000_000 + uid)
		created_at: time.now()
	}
}

fn found(mut r MailRepository, text string) ![]u32 {
	return r.search_emails(text, [], 100)!.map(it.uid)
}

fn check_index(mut db Database) ! {
	// Fails if the index contains leftovers of old messages.
	total := db.db.exec("SELECT count(*) FROM mail_search WHERE mail_search MATCH 'zoe';")!
	mails := db.db.exec('SELECT count(*) FROM emails;')!
	assert total[0].vals == mails[0].vals
	db.db.exec("INSERT INTO mail_search (mail_search) VALUES ('integrity-check');")!
}

fn test_search_finds_words_anywhere() {
	mut db := open_database(':memory:')!
	defer {
		db.close()
	}
	mut mails := new_mail_repository(&db)
	mails.save_email(message(1, "Réunion d'été", 'a '.repeat(1000) + 'budget'))!
	mails.save_email(message(2, 'Invoice', 'Amount: 12,50 €'))!

	assert found(mut mails, 'REUNION ete')! == [u32(1)]
	assert found(mut mails, 'réun')! == [u32(1)], 'the beginning of a word is enough'
	assert found(mut mails, 'budget')! == [u32(1)], 'beyond the preview'
	assert found(mut mails, 'budget invoice')! == []u32{}, 'all words are required'
	assert found(mut mails, 'zoe@example.com')! == [u32(2), 1], 'from newest to oldest'
	assert found(mut mails, 'équipe "north"')! == [u32(2), 1]
	assert found(mut mails, 'address')! == []u32{}, 'JSON key'
	assert found(mut mails, '12,50 €')! == [u32(2)]
	assert mails.search_emails('zoe', [], 1)!.len == 1

	// Nothing that is typed is understood as FTS5 syntax.
	for text in ['', '"', '*', '-', 'subject:', 'a AND', 'NOT', '(', '"*"', "';", '^x', 'x\0y',
		'€', '🎉', 'NEAR(a b)', '{subject}:x'] {
		found(mut mails, text)!
	}
}

fn test_index_follows_every_write() {
	mut db := open_database(':memory:')!
	defer {
		db.close()
	}
	mut mails := new_mail_repository(&db)
	mails.save_email(message(1, 'Old', 'one'))!
	mails.save_email(message(2, 'Other', 'two'))!
	mails.save_email(message(1, 'New', 'three'))!
	assert found(mut mails, 'old')! == []u32{}
	assert found(mut mails, 'new')! == [u32(1)]
	check_index(mut db)!

	mails.mark_read('f#1')!
	check_index(mut db)!
	db.db.exec("DELETE FROM emails WHERE folder_id = 'f' AND uid = 1;")!
	assert found(mut mails, 'new')! == []u32{}
	check_index(mut db)!
	mails.save_email(message(3, 'Façade', 'x'))!
	assert found(mut mails, 'new')! == []u32{}
	assert found(mut mails, 'facade')! == [u32(3)]
	check_index(mut db)!
}

fn test_older_databases_are_indexed_once() {
	mut db := open_database(':memory:')!
	defer {
		db.close()
	}
	for name in ['insert', 'delete', 'update'] {
		db.db.exec('DROP TRIGGER mail_search_${name};')!
	}
	db.db.exec('DROP TABLE mail_search;')!
	mut mails := new_mail_repository(&db)
	mails.save_email(message(1, 'Old database', 'x'))!
	// Columns empty or missing in the very first versions.
	db.db.exec("INSERT INTO emails (id, folder_id, from_name) VALUES ('old', 'f', 'Zoé');")!
	create_mail_search(db.db)!
	create_mail_search(db.db)!
	assert found(mut mails, 'old')! == [u32(1)]
	check_index(mut db)!
	db.db.exec('DELETE FROM emails;')!
	check_index(mut db)!
}

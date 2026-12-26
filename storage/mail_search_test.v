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
		to:         [domain.EmailAddress{'Équipe "Nord"', 'nord@example.com'}]
		body_text:  body
		date:       time.unix(1_700_000_000 + uid)
		created_at: time.now()
	}
}

fn found(mut r MailRepository, text string) ![]u32 {
	return r.search_emails(text, [], 100)!.map(it.uid)
}

fn check_index(mut db Database) ! {
	// Échoue si l'index contient des restes d'anciens messages.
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
	mails.save_email(message(2, 'Facture', 'Montant : 12,50 €'))!

	assert found(mut mails, 'REUNION ete')! == [u32(1)]
	assert found(mut mails, 'réun')! == [u32(1)], "le début d'un mot suffit"
	assert found(mut mails, 'budget')! == [u32(1)], "au-delà de l'aperçu"
	assert found(mut mails, 'budget facture')! == []u32{}, 'tous les mots sont exigés'
	assert found(mut mails, 'zoe@example.com')! == [u32(2), 1], 'du plus récent au plus ancien'
	assert found(mut mails, 'équipe "nord"')! == [u32(2), 1]
	assert found(mut mails, 'address')! == []u32{}, 'clé JSON'
	assert found(mut mails, '12,50 €')! == [u32(2)]
	assert mails.search_emails('zoe', [], 1)!.len == 1

	// Rien de ce qui est saisi n'est compris comme une syntaxe FTS5.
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
	mails.save_email(message(1, 'Ancien', 'un'))!
	mails.save_email(message(2, 'Autre', 'deux'))!
	mails.save_email(message(1, 'Nouveau', 'trois'))!
	assert found(mut mails, 'ancien')! == []u32{}
	assert found(mut mails, 'nouveau')! == [u32(1)]
	check_index(mut db)!

	mails.mark_read('f#1')!
	check_index(mut db)!
	db.db.exec("DELETE FROM emails WHERE folder_id = 'f' AND uid = 1;")!
	assert found(mut mails, 'nouveau')! == []u32{}
	check_index(mut db)!
	mails.save_email(message(3, 'Remplaçant', 'x'))!
	assert found(mut mails, 'nouveau')! == []u32{}
	assert found(mut mails, 'remplacant')! == [u32(3)]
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
	mails.save_email(message(1, 'Ancienne base', 'x'))!
	// Colonnes vides ou absentes des toutes premières versions.
	db.db.exec("INSERT INTO emails (id, folder_id, from_name) VALUES ('vieux', 'f', 'Zoé');")!
	create_mail_search(db.db)!
	create_mail_search(db.db)!
	assert found(mut mails, 'ancienne')! == [u32(1)]
	check_index(mut db)!
	db.db.exec('DELETE FROM emails;')!
	check_index(mut db)!
}

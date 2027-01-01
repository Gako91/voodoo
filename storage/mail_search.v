module storage

import db.sqlite
import domain
import json2

const indexed_columns = 'subject, from_name, from_address, to_list, cc_list, body_text'

// create_mail_search prepares the full-text index of the mail. It does not keep the
// text itself: to remove a message, FTS5 needs the indexed values. Triggers keep it
// up to date, whichever query does the writing.
fn create_mail_search(db sqlite.DB) ! {
	exists := db.exec("SELECT 1 FROM sqlite_master WHERE name = 'mail_search';")!.len > 0
	if !exists {
		db.exec('CREATE VIRTUAL TABLE mail_search USING fts5(${indexed_columns}, content=\'\', tokenize="unicode61 remove_diacritics 2");')!
		db.exec('INSERT INTO mail_search (rowid, ${indexed_columns}) SELECT ${indexed_values('emails')} FROM emails;')!
	}
	insert := 'INSERT INTO mail_search (rowid, ${indexed_columns}) VALUES (${indexed_values('new')});'
	remove := "INSERT INTO mail_search (mail_search, rowid, ${indexed_columns}) VALUES ('delete', ${indexed_values('old')});"
	db.exec('CREATE TRIGGER IF NOT EXISTS mail_search_insert AFTER INSERT ON emails BEGIN ${insert} END;')!
	db.exec('CREATE TRIGGER IF NOT EXISTS mail_search_delete AFTER DELETE ON emails BEGIN ${remove} END;')!
	db.exec('CREATE TRIGGER IF NOT EXISTS mail_search_update AFTER UPDATE OF ${indexed_columns} ON emails BEGIN ${remove} ${insert} END;')!
}

// forget_search_index removes the index from a database copied by VACUUM, which may
// renumber the rows; open_database rebuilds it.
fn forget_search_index(path string) ! {
	mut db := sqlite.connect(path)!
	defer {
		db.close() or {}
	}
	for name in ['insert', 'delete', 'update'] {
		db.exec('DROP TRIGGER IF EXISTS mail_search_${name};')!
	}
	db.exec('DROP TABLE IF EXISTS mail_search;')!
}

// indexed_values gives, for the row `row`, its number and its indexed texts.
fn indexed_values(row string) string {
	return '${row}.rowid, ${row}.subject, ${row}.from_name, ${row}.from_address, ${people(row, 'to_list')}, ${people(row, 'cc_list')}, ${row}.body_text'
}

// people extracts names and addresses: the JSON keys must not be found.
fn people(row string, column string) string {
	list := '${row}.${column}'
	return "(SELECT group_concat(coalesce(json_extract(value, '$.name'), '') || ' ' || coalesce(json_extract(value, '$.address'), ''), ' ') FROM json_each(CASE WHEN json_valid(${list}) THEN ${list} ELSE '[]' END))"
}

// match_query looks for each typed word, or its beginning. Within quotes, no sign is
// taken for an FTS5 operator.
fn match_query(text string) string {
	return domain.search_words(text).map('"' + it.replace('"', '""') + '"*').join(' ')
}

// search_emails returns, across all folders, the `limit` most recent messages that
// contain all the words of `text`, ignoring accents, or that the server found
// (`found`): it also searches what Voodoo has not read.
pub fn (mut r MailRepository) search_emails(text string, found []string, limit int) ![]domain.Email {
	query := match_query(text)
	if query == '' {
		return []
	}
	rows := r.db.db.exec_param2('SELECT ${email_list_columns}, substr(body_text, 1, ${preview_length}) FROM emails WHERE rowid IN (SELECT rowid FROM mail_search WHERE mail_search MATCH ?) OR id IN (SELECT value FROM json_each(?)) ORDER BY date DESC, uid DESC LIMIT ${limit};',
		query, json2.encode(found))!
	return rows.map(email_from_row(it))
}

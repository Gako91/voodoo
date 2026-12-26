module storage

import db.sqlite
import domain
import json2

const indexed_columns = 'subject, from_name, from_address, to_list, cc_list, body_text'

// create_mail_search prépare l'index plein texte du courrier. Il ne garde pas le
// texte lui-même : pour retirer un message, FTS5 a besoin des valeurs indexées.
// Des déclencheurs le tiennent à jour, quelle que soit la requête qui écrit.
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

// forget_search_index retire l'index d'une base recopiée par VACUUM, qui peut
// renuméroter les lignes ; open_database le reconstruit.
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

// indexed_values donne, pour la ligne `row`, son numéro et ses textes indexés.
fn indexed_values(row string) string {
	return '${row}.rowid, ${row}.subject, ${row}.from_name, ${row}.from_address, ${people(row, 'to_list')}, ${people(row, 'cc_list')}, ${row}.body_text'
}

// people extrait noms et adresses : les clés du JSON ne doivent pas être trouvées.
fn people(row string, column string) string {
	list := '${row}.${column}'
	return "(SELECT group_concat(coalesce(json_extract(value, '$.name'), '') || ' ' || coalesce(json_extract(value, '$.address'), ''), ' ') FROM json_each(CASE WHEN json_valid(${list}) THEN ${list} ELSE '[]' END))"
}

// match_query cherche chaque mot saisi, ou son début. Entre guillemets, aucun
// signe n'est pris pour un opérateur de FTS5.
fn match_query(text string) string {
	return domain.search_words(text).map('"' + it.replace('"', '""') + '"*').join(' ')
}

// search_emails renvoie, tous dossiers confondus, les `limit` messages les plus
// récents qui contiennent tous les mots de `text`, sans tenir compte des accents,
// ou que le serveur a trouvés (`found`) : il cherche aussi dans ce que Voodoo n'a pas lu.
pub fn (mut r MailRepository) search_emails(text string, found []string, limit int) ![]domain.Email {
	query := match_query(text)
	if query == '' {
		return []
	}
	rows := r.db.db.exec_param2('SELECT ${email_list_columns}, substr(body_text, 1, ${preview_length}) FROM emails WHERE rowid IN (SELECT rowid FROM mail_search WHERE mail_search MATCH ?) OR id IN (SELECT value FROM json_each(?)) ORDER BY date DESC, uid DESC LIMIT ${limit};',
		query, json2.encode(found))!
	return rows.map(email_from_row(it))
}

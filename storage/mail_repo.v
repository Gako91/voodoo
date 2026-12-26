module storage

import db.sqlite
import domain
import json2
import time

const email_columns = 'id, account_id, folder_id, message_id, subject, from_name, from_address, body_html, date, is_read, is_flagged, is_draft, priority, in_reply_to, created_at, uid, to_list, cc_list, reply_to_list, attachments, html_known, is_apart'
// La mise en page peut contenir des images : seule sa présence est lue ici.
const email_list_columns = "id, account_id, folder_id, message_id, subject, from_name, from_address, coalesce(body_html, '') != '', date, is_read, is_flagged, is_draft, priority, in_reply_to, created_at, uid, to_list, cc_list, reply_to_list, attachments, html_known, is_apart"
const preview_length = 300
// INSERT OR REPLACE effacerait l'ancienne ligne sans prévenir l'index de recherche.
const email_replacement = 'read_here = 0, ' +
	(email_columns + ', body_text').split(', ').map('${it} = excluded.${it}').join(', ')

pub struct MailRepository {
pub mut:
	db &Database
}

pub fn new_mail_repository(db &Database) MailRepository {
	return MailRepository{
		db: db
	}
}

pub fn (mut r MailRepository) get_email_by_id(id string) !domain.Email {
	rows := r.db.db.exec_param('SELECT ${email_list_columns}, body_text FROM emails WHERE id = ?;', id)!
	if rows.len == 0 {
		return error('Message introuvable')
	}
	return email_from_row(rows[0])
}

// list_emails renvoie les `limit` messages les plus récents ; leur texte est réduit à un aperçu
// et le corps HTML est omis. Les résultats de recherche plus anciens n'y sont pas : la
// liste aurait un trou.
pub fn (mut r MailRepository) list_emails(folder_id string, limit int) ![]domain.Email {
	rows := r.db.db.exec_param('SELECT ${email_list_columns}, substr(body_text, 1, ${preview_length}) FROM emails WHERE folder_id = ? AND is_apart = 0 ORDER BY date DESC, uid DESC LIMIT ${limit};',
		folder_id)!
	return rows.map(email_from_row(it))
}

// list_inboxes réunit les réceptions de tous les comptes. La liste s'arrête à la
// première date où l'une d'elles n'est plus complète : plus loin, il manquerait
// des messages sans que rien ne le montre.
pub fn (mut r MailRepository) list_inboxes(limit int) ![]domain.Email {
	mut complete_from := ''
	// Le plus petit numéro est le plus ancien arrivé, même si un message a été
	// déplacé vers la réception depuis.
	for row in r.db.db.exec("SELECT (SELECT date FROM emails WHERE folder_id = folders.id AND is_apart = 0 ORDER BY uid LIMIT 1) FROM folders WHERE folder_type = 'inbox' AND has_older = 1;")! {
		if row.vals[0] > complete_from {
			complete_from = row.vals[0]
		}
	}
	rows := r.db.db.exec_param("SELECT ${email_list_columns}, substr(body_text, 1, ${preview_length}) FROM emails WHERE folder_id IN (SELECT id FROM folders WHERE folder_type = 'inbox') AND is_apart = 0 AND date >= ? ORDER BY date DESC, uid DESC LIMIT ${limit};",
		complete_from)!
	return rows.map(email_from_row(it))
}

// list_unread réunit les messages non lus d'un compte, et ceux de `kept`, lus
// depuis l'ouverture de la liste. Chez Gmail, un message figure dans plusieurs
// dossiers : il n'est montré qu'une fois, et pas s'il a été lu dans l'un d'eux.
pub fn (mut r MailRepository) list_unread(account_id string, kept []string, limit int) ![]domain.Email {
	listed := "%.folder_type NOT IN ('trash', 'spam', 'drafts') AND %.is_view = 0"
	rank := "(%.holds_all, %.folder_type != 'inbox', %.id)"
	better := 'copy.is_read > emails.is_read OR (copy.is_read = emails.is_read AND ${rank.replace('%', 'other')} < ${rank.replace('%', 'own')})'
	copies := 'SELECT 1 FROM emails copy JOIN folders other ON other.id = copy.folder_id JOIN folders own ON own.id = emails.folder_id WHERE copy.account_id = emails.account_id AND copy.message_id = emails.message_id AND copy.folder_id != emails.folder_id AND ${listed.replace('%', 'other')} AND (${better})'
	rows := r.db.db.exec_param_many("SELECT ${email_list_columns}, substr(body_text, 1, ${preview_length}) FROM emails WHERE folder_id IN (SELECT id FROM folders WHERE account_id = ? AND ${listed.replace('%', 'folders')}) AND (id IN (SELECT value FROM json_each(?)) OR (is_read = 0 AND (message_id = '' OR NOT EXISTS (SELECT 1 FROM folders WHERE account_id = emails.account_id AND holds_all = 1) OR NOT EXISTS (${copies})))) ORDER BY date DESC, uid DESC LIMIT ${limit};", [
		account_id,
		json2.encode(kept),
	])!
	return rows.map(email_from_row(it))
}

fn email_from_row(row sqlite.Row) domain.Email {
	v := row.vals
	return domain.Email{
		id:          v[0]
		account_id:  v[1]
		folder_id:   v[2]
		message_id:  v[3]
		subject:     v[4]
		from:        domain.EmailAddress{
			name:    v[5]
			address: v[6]
		}
		has_html:    v[7] == '1'
		date:        time.parse_iso8601(v[8]) or { time.now() }
		is_read:     v[9] == '1'
		is_flagged:  v[10] == '1'
		is_draft:    v[11] == '1'
		priority:    domain.EmailPriority.from_string(v[12]) or { domain.EmailPriority.normal }
		in_reply_to: v[13]
		created_at:  time.parse_iso8601(v[14]) or { time.now() }
		uid:         v[15].u32()
		to:          decode_list[domain.EmailAddress](v[16])
		cc:          decode_list[domain.EmailAddress](v[17])
		reply_to:    decode_list[domain.EmailAddress](v[18])
		attachments: decode_list[domain.Attachment](v[19])
		html_known:  v[20] == '1'
		is_apart:    v[21] == '1'
		body_text:   v[22]
	}
}

fn decode_list[T](raw string) []T {
	return if raw == '' { []T{} } else { json2.decode[[]T](raw) or { []T{} } }
}

fn flag(value bool) string {
	return if value { '1' } else { '0' }
}

pub fn (mut r MailRepository) save_email(email domain.Email) ! {
	r.db.db.exec_param_many('INSERT INTO emails (${email_columns}, body_text) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET ${email_replacement};', [
		email.id,
		email.account_id,
		email.folder_id,
		email.message_id,
		email.subject,
		email.from.name,
		email.from.address,
		email.body_html,
		email.date.format_ss(),
		flag(email.is_read),
		flag(email.is_flagged),
		flag(email.is_draft),
		email.priority.str(),
		email.in_reply_to,
		email.created_at.format_ss(),
		email.uid.str(),
		json2.encode(email.to),
		json2.encode(email.cc),
		json2.encode(email.reply_to),
		json2.encode(email.attachments),
		flag(email.html_known),
		flag(email.is_apart),
		email.body_text,
	])!
}

// body_html renvoie la mise en page d'origine : à nettoyer avant de l'afficher.
pub fn (mut r MailRepository) body_html(id string) !string {
	rows := r.db.db.exec_param('SELECT body_html FROM emails WHERE id = ?;', id)!
	return if rows.len == 0 { '' } else { rows[0].vals[0] }
}

// save_html garde la mise en page lue après coup ; vide, le message n'en a pas.
pub fn (mut r MailRepository) save_html(id string, html string) ! {
	r.db.db.exec_param2('UPDATE emails SET body_html = ?, html_known = 1 WHERE id = ?;', html, id)!
}

pub fn (mut r MailRepository) delete_email(id string) ! {
	r.db.db.exec_param('DELETE FROM emails WHERE id = ?;', id)!
}

// message_ids renvoie les Message-ID présents pour un compte.
pub fn (mut r MailRepository) message_ids(account_id string) !map[string]bool {
	mut found := map[string]bool{}
	for row in r.db.db.exec_param("SELECT DISTINCT message_id FROM emails WHERE account_id = ? AND message_id != '';",
		account_id)! {
		found[row.vals[0]] = true
	}
	return found
}

// mark_read retient la lecture ; read_here reste à 1 tant que le serveur
// l'ignore. Renvoie false si le message était déjà lu.
pub fn (mut r MailRepository) mark_read(id string) !bool {
	r.db.db.exec_param('UPDATE emails SET is_read = 1, read_here = 1 WHERE id = ? AND is_read = 0;', id)!
	return r.db.db.get_affected_rows_count() > 0
}

// unsent_reads renvoie, par dossier, les lectures que le serveur ignore.
pub fn (mut r MailRepository) unsent_reads() ![]domain.ReadMarks {
	mut marks := []domain.ReadMarks{}
	mut uids := map[string][]u32{}
	for row in r.db.db.exec('SELECT folder_id, uid FROM emails WHERE read_here = 1;')! {
		uids[row.vals[0]] << row.vals[1].u32()
	}
	mut folders := new_folder_repository(r.db)
	for folder in folders.list_folders()! {
		if folder.id in uids {
			marks << domain.ReadMarks{
				folder: folder
				uids:   uids[folder.id]
			}
		}
	}
	return marks
}

// reads_sent retient que le serveur connaît désormais ces lectures.
pub fn (mut r MailRepository) reads_sent(marks domain.ReadMarks) ! {
	r.db.transaction('reads_sent', fn [mut r, marks] () ! {
		for uid in marks.uids {
			r.db.db.exec_param2('UPDATE emails SET read_here = 0 WHERE folder_id = ? AND uid = ?;',
				marks.folder.id, uid.str())!
		}
	})!
}

// unread_counts renvoie le nombre de messages non lus par dossier.
pub fn (mut r MailRepository) unread_counts() !map[string]int {
	mut counts := map[string]int{}
	for row in r.db.db.exec('SELECT folder_id, count(*) FROM emails WHERE is_read = 0 AND is_apart = 0 GROUP BY folder_id;')! {
		counts[row.vals[0]] = row.vals[1].int()
	}
	return counts
}

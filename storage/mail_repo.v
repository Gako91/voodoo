module storage

import domain
import time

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
	rows := r.db.db.exec_param('SELECT id, account_id, folder_id, message_id, subject, from_name, from_address, body_text, body_html, date, is_read, is_flagged, is_draft, priority, in_reply_to, created_at FROM emails WHERE id = ?;', id)!
	if rows.len == 0 {
		return error('Email non trouvé avec id: ${id}')
	}
	row := rows[0]
	return domain.Email{
		id:          row.vals[0]
		account_id:  row.vals[1]
		folder_id:   row.vals[2]
		message_id:  row.vals[3]
		subject:     row.vals[4]
		from:        domain.EmailAddress{
			name:    row.vals[5]
			address: row.vals[6]
		}
		body_text:   row.vals[7]
		body_html:   row.vals[8]
		date:        time.parse_iso8601(row.vals[9]) or { time.now() }
		is_read:     row.vals[10] == '1'
		is_flagged:  row.vals[11] == '1'
		is_draft:    row.vals[12] == '1'
		in_reply_to: row.vals[14]
		created_at:  time.parse_iso8601(row.vals[15]) or { time.now() }
	}
}

pub fn (mut r MailRepository) list_emails(folder_id string) ![]domain.Email {
	mut emails := []domain.Email{}
	rows := r.db.db.exec_param('SELECT id, account_id, folder_id, message_id, subject, from_name, from_address, body_text, body_html, date, is_read, is_flagged, is_draft, priority, in_reply_to, created_at FROM emails WHERE folder_id = ? ORDER BY date DESC;', folder_id)!
	for row in rows {
		emails << domain.Email{
			id:         row.vals[0]
			account_id: row.vals[1]
			folder_id:  row.vals[2]
			message_id: row.vals[3]
			subject:    row.vals[4]
			from:       domain.EmailAddress{
				name:    row.vals[5]
				address: row.vals[6]
			}
			body_text:  row.vals[7]
			body_html:  row.vals[8]
			date:       time.parse_iso8601(row.vals[9]) or { time.now() }
			is_read:    row.vals[10] == '1'
			is_flagged: row.vals[11] == '1'
			is_draft:   row.vals[12] == '1'
			created_at: time.parse_iso8601(row.vals[15]) or { time.now() }
		}
	}
	return emails
}

pub fn (mut r MailRepository) save_email(email domain.Email) ! {
	is_read := if email.is_read { 1 } else { 0 }
	is_flagged := if email.is_flagged { 1 } else { 0 }
	is_draft := if email.is_draft { 1 } else { 0 }
	date_str := email.date.format_ss()
	created_at_str := email.created_at.format_ss()

	r.db.db.exec_param_many('INSERT OR REPLACE INTO emails (id, account_id, folder_id, message_id, subject, from_name, from_address, body_text, body_html, date, is_read, is_flagged, is_draft, priority, in_reply_to, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);', [
		email.id,
		email.account_id,
		email.folder_id,
		email.message_id,
		email.subject,
		email.from.name,
		email.from.address,
		email.body_text,
		email.body_html,
		date_str,
		is_read.str(),
		is_flagged.str(),
		is_draft.str(),
		'normal',
		email.in_reply_to,
		created_at_str,
	])!
}

pub fn (mut r MailRepository) delete_email(id string) ! {
	r.db.db.exec_param('DELETE FROM emails WHERE id = ?;', id)!
}

pub fn (mut r MailRepository) mark_read(id string) ! {
	r.db.db.exec_param('UPDATE emails SET is_read = 1 WHERE id = ?;', id)!
}

// unread_counts renvoie le nombre de messages non lus par dossier.
pub fn (mut r MailRepository) unread_counts() !map[string]int {
	mut counts := map[string]int{}
	for row in r.db.db.exec('SELECT folder_id, count(*) FROM emails WHERE is_read = 0 GROUP BY folder_id;')! {
		counts[row.vals[0]] = row.vals[1].int()
	}
	return counts
}

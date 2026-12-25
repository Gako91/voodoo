module storage

import db.sqlite

@[heap]
pub struct Database {
pub mut:
	db sqlite.DB
}

pub fn open_database(path string) !Database {
	mut db := sqlite.connect(path)!

	// Initialisation du schéma de base de données
	db.exec('CREATE TABLE IF NOT EXISTS accounts (
		id TEXT PRIMARY KEY,
		name TEXT,
		email_address TEXT,
		account_type TEXT,
		incoming_host TEXT,
		incoming_port INTEGER,
		incoming_security TEXT,
		incoming_username TEXT,
		outgoing_host TEXT,
		outgoing_port INTEGER,
		outgoing_security TEXT,
		outgoing_username TEXT,
		is_active INTEGER,
		created_at TEXT,
		updated_at TEXT
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS folders (
		id TEXT PRIMARY KEY,
		account_id TEXT,
		name TEXT,
		folder_type TEXT,
		parent_id TEXT,
		unread_cnt INTEGER,
		total_cnt INTEGER,
		remote_path TEXT
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS emails (
		id TEXT PRIMARY KEY,
		account_id TEXT,
		folder_id TEXT,
		message_id TEXT,
		subject TEXT,
		from_name TEXT,
		from_address TEXT,
		body_text TEXT,
		body_html TEXT,
		date TEXT,
		is_read INTEGER,
		is_flagged INTEGER,
		is_draft INTEGER,
		priority TEXT,
		in_reply_to TEXT,
		created_at TEXT
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS contacts (
		id TEXT PRIMARY KEY,
		account_id TEXT,
		first_name TEXT,
		last_name TEXT,
		middle_name TEXT,
		nickname TEXT NOT NULL DEFAULT \'\',
		organization TEXT,
		job_title TEXT,
		notes TEXT,
		avatar_url TEXT,
		vcard_uid TEXT,
		created_at TEXT,
		updated_at TEXT
	);')!

	// Bases créées avant l'ajout du surnom.
	if 'nickname' !in db.columns('contacts')! {
		db.exec('ALTER TABLE contacts ADD COLUMN nickname TEXT NOT NULL DEFAULT \'\';')!
	}

	db.exec('CREATE TABLE IF NOT EXISTS contact_emails (
		contact_id TEXT NOT NULL,
		position INTEGER NOT NULL,
		label TEXT,
		address TEXT,
		PRIMARY KEY (contact_id, position)
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS contact_phones (
		contact_id TEXT NOT NULL,
		position INTEGER NOT NULL,
		label TEXT,
		number TEXT,
		PRIMARY KEY (contact_id, position)
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS contact_addresses (
		contact_id TEXT NOT NULL,
		position INTEGER NOT NULL,
		label TEXT,
		street TEXT,
		city TEXT,
		state TEXT,
		postal_code TEXT,
		country TEXT,
		PRIMARY KEY (contact_id, position)
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS settings (
		key TEXT PRIMARY KEY,
		value TEXT NOT NULL
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS events (
		id TEXT PRIMARY KEY,
		calendar_id TEXT,
		uid TEXT,
		title TEXT,
		description TEXT,
		location TEXT,
		start_time TEXT,
		end_time TEXT,
		is_all_day INTEGER,
		status TEXT,
		recurrence TEXT,
		created_at TEXT,
		updated_at TEXT
	);')!

	return Database{
		db: db
	}
}

pub fn (mut d Database) close() {
	d.db.close() or {}
}

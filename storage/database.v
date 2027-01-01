module storage

import db.sqlite
import domain

@[heap]
pub struct Database {
pub mut:
	db sqlite.DB
}

pub fn open_database(path string) !Database {
	mut db := sqlite.connect(path)!

	// Set up the database schema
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

	add_column(db, 'accounts', 'caldav_url', "TEXT NOT NULL DEFAULT ''")!
	add_column(db, 'accounts', 'provider', "TEXT NOT NULL DEFAULT 'none'")!
	add_column(db, 'accounts', 'signature', "TEXT NOT NULL DEFAULT ''")!

	add_column(db, 'accounts', 'carddav_url', "TEXT NOT NULL DEFAULT ''")!

	db.exec('CREATE TABLE IF NOT EXISTS address_books (
		id TEXT PRIMARY KEY,
		account_id TEXT NOT NULL,
		name TEXT NOT NULL,
		version TEXT NOT NULL,
		can_edit INTEGER NOT NULL DEFAULT 0
	);')!

	db.exec('CREATE TABLE IF NOT EXISTS calendars (
		id TEXT PRIMARY KEY,
		account_id TEXT NOT NULL,
		name TEXT NOT NULL,
		color TEXT NOT NULL,
		caldav_url TEXT NOT NULL,
		version TEXT NOT NULL,
		read_on TEXT NOT NULL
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

	db.exec("CREATE TABLE IF NOT EXISTS contacts (
		id TEXT PRIMARY KEY,
		account_id TEXT,
		first_name TEXT,
		last_name TEXT,
		middle_name TEXT,
		nickname TEXT NOT NULL DEFAULT '',
		organization TEXT,
		job_title TEXT,
		notes TEXT,
		avatar_url TEXT,
		vcard_uid TEXT,
		created_at TEXT,
		updated_at TEXT
	);")!

	// Databases created before nicknames were added.
	add_column(db, 'contacts', 'nickname', "TEXT NOT NULL DEFAULT ''")!
	// Databases older than CardDAV address books.
	add_column(db, 'contacts', 'book_id', "TEXT NOT NULL DEFAULT ''")!
	migrate_contact_files(db)!
	// Databases older than IMAP sync.
	add_column(db, 'folders', 'uid_validity', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'folders', 'is_synced', 'INTEGER NOT NULL DEFAULT 0')!
	migrate_older_mail(db)!
	add_column(db, 'folders', 'holds_all', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'folders', 'is_view', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'emails', 'uid', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'emails', 'read_here', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'emails', 'html_known', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'emails', 'is_apart', 'INTEGER NOT NULL DEFAULT 0')!
	for name in ['to_list', 'cc_list', 'reply_to_list', 'attachments'] {
		add_column(db, 'emails', name, "TEXT NOT NULL DEFAULT ''")!
	}
	db.exec('CREATE INDEX IF NOT EXISTS emails_by_folder ON emails (folder_id, date);')!
	db.exec('CREATE INDEX IF NOT EXISTS emails_by_uid ON emails (folder_id, uid);')!
	db.exec('CREATE INDEX IF NOT EXISTS emails_by_message ON emails (account_id, message_id);')!
	create_mail_search(db)!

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

	rename_labels(db)!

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

	// Databases older than Outlook calendars.
	add_column(db, 'events', 'is_meeting', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'calendars', 'can_edit', 'INTEGER NOT NULL DEFAULT 0')!
	add_column(db, 'calendars', 'is_default', 'INTEGER NOT NULL DEFAULT 0')!
	migrate_event_files(db)!

	db.exec('CREATE INDEX IF NOT EXISTS events_by_start ON events (start_time);')!
	db.exec('CREATE INDEX IF NOT EXISTS events_by_calendar ON events (calendar_id);')!

	return Database{
		db: db
	}
}

// migrate_older_mail adds has_older to databases older than "Load more".
fn migrate_older_mail(db sqlite.DB) ! {
	if 'has_older' !in db.columns('folders')! {
		add_column(db, 'folders', 'has_older', 'INTEGER NOT NULL DEFAULT 0')!
		// Only reading again will tell whether older messages remain.
		db.exec('UPDATE folders SET is_synced = 0;')!
	}
}

// migrate_event_files causes calendars to be read again in databases older than
// CalDAV writing: they lack the address of each event.
fn migrate_event_files(db sqlite.DB) ! {
	if 'href' !in db.columns('events')! {
		add_column(db, 'events', 'etag', "TEXT NOT NULL DEFAULT ''")!
		db.exec("UPDATE calendars SET version = '';")!
		add_column(db, 'events', 'href', "TEXT NOT NULL DEFAULT ''")!
	}
}

// migrate_contact_files causes address books to be read again in databases older
// than CardDAV writing: they lack the version of each contact.
fn migrate_contact_files(db sqlite.DB) ! {
	add_column(db, 'address_books', 'can_edit', 'INTEGER NOT NULL DEFAULT 0')!
	if 'etag' !in db.columns('contacts')! {
		db.exec("UPDATE address_books SET version = '';")!
		add_column(db, 'contacts', 'etag', "TEXT NOT NULL DEFAULT ''")!
	}
}

// rename_labels converts databases that stored contact labels in French.
fn rename_labels(db sqlite.DB) ! {
	for table in contact_detail_tables {
		for old, label in {
			'Travail':  domain.phone_work
			'Domicile': domain.phone_home
			'Autre':    domain.label_other
		} {
			db.exec_param_many('UPDATE ${table} SET label = ? WHERE label = ?;', [
				label,
				old,
			])!
		}
	}
}

fn add_column(db sqlite.DB, table string, column string, definition string) ! {
	if column !in db.columns(table)! {
		db.exec('ALTER TABLE ${table} ADD COLUMN ${column} ${definition};')!
	}
}

// transaction runs `work`, all or nothing.
pub fn (mut d Database) transaction(name string, work fn () !) ! {
	d.db.savepoint(name)!
	work() or {
		d.db.rollback_to(name) or {}
		d.db.release_savepoint(name) or {}
		return err
	}
	d.db.release_savepoint(name)!
}

pub fn (mut d Database) close() {
	d.db.close() or {}
}

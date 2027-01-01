module storage

import db.sqlite
import domain
import os

fn test_old_database_is_imported_once() {
	root := os.join_path(os.vtmp_dir(), 'voodoo_database_${os.getpid()}')
	os.mkdir_all(root)!
	defer {
		os.rmdir_all(root) or {}
	}
	source := os.join_path(root, 'old.db')
	target := os.join_path(root, 'data', 'voodoo.db')
	assert !import_database(source, target)!, 'nothing to import'

	mut old := open_database(source)!
	old.set_setting('theme', 'dark')!
	// The search index must point to the same messages after the copy.
	mut old_mails := new_mail_repository(&old)
	for id in ['a', 'b'] {
		old_mails.save_email(domain.Email{ id: id, subject: 'subject${id}' })!
	}
	old_mails.delete_email('a')!
	// Import while another window is still using the database.
	assert import_database(source, target)!
	old.set_setting('theme', 'light')!
	old.close()
	assert !import_database(source, target)!, 'the new database must not be overwritten'

	mut copy := open_database(target)!
	assert copy.get_setting('theme')! == 'dark'
	mut mails := new_mail_repository(&copy)
	assert mails.search_emails('subjectb', []string{}, 10)!.map(it.id) == ['b']
	copy.close()
	assert os.is_file(source)
	assert os.ls(os.dir(target))! == ['voodoo.db']
	assert os.stat(target)!.mode & 0o777 == 0o600
}

fn test_foreign_or_broken_files_are_not_imported() {
	root := os.join_path(os.vtmp_dir(), 'voodoo_other_${os.getpid()}')
	os.mkdir_all(root)!
	defer {
		os.rmdir_all(root) or {}
	}
	target := os.join_path(root, 'data', 'voodoo.db')
	foreign := os.join_path(root, 'other.db')
	mut other := sqlite.connect(foreign)!
	other.exec('CREATE TABLE accounts (id TEXT);')!
	other.close()!
	assert !import_database(foreign, target)!

	broken := os.join_path(root, 'broken.db')
	os.write_file(broken, 'this is not an SQLite database, but long enough for a complete header'.repeat(4))!
	if _ := import_database(broken, target) {
		assert false, 'an unreadable database must be reported'
	}
	assert !os.exists(target)
}

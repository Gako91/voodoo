module storage

import db.sqlite
import domain
import os

fn test_old_database_is_imported_once() {
	root := os.join_path(os.vtmp_dir(), 'voodoo_base_${os.getpid()}')
	os.mkdir_all(root)!
	defer {
		os.rmdir_all(root) or {}
	}
	source := os.join_path(root, 'ancien.db')
	target := os.join_path(root, 'donnees', 'voodoo.db')
	assert !import_database(source, target)!, 'rien à reprendre'

	mut old := open_database(source)!
	old.set_setting('theme', 'dark')!
	// L'index de recherche doit désigner les mêmes messages après la copie.
	mut old_mails := new_mail_repository(&old)
	for id in ['a', 'b'] {
		old_mails.save_email(domain.Email{ id: id, subject: 'sujet${id}' })!
	}
	old_mails.delete_email('a')!
	// Reprise pendant qu'une autre fenêtre utilise encore la base.
	assert import_database(source, target)!
	old.set_setting('theme', 'light')!
	old.close()
	assert !import_database(source, target)!, 'la nouvelle base ne doit pas être écrasée'

	mut copy := open_database(target)!
	assert copy.get_setting('theme')! == 'dark'
	mut mails := new_mail_repository(&copy)
	assert mails.search_emails('sujetb', []string{}, 10)!.map(it.id) == ['b']
	copy.close()
	assert os.is_file(source)
	assert os.ls(os.dir(target))! == ['voodoo.db']
	assert os.stat(target)!.mode & 0o777 == 0o600
}

fn test_foreign_or_broken_files_are_not_imported() {
	root := os.join_path(os.vtmp_dir(), 'voodoo_autre_${os.getpid()}')
	os.mkdir_all(root)!
	defer {
		os.rmdir_all(root) or {}
	}
	target := os.join_path(root, 'donnees', 'voodoo.db')
	foreign := os.join_path(root, 'autre.db')
	mut other := sqlite.connect(foreign)!
	other.exec('CREATE TABLE accounts (id TEXT);')!
	other.close()!
	assert !import_database(foreign, target)!

	broken := os.join_path(root, 'abime.db')
	os.write_file(broken, 'ceci n’est pas une base SQLite, mais assez long pour un en-tête complet'.repeat(4))!
	if _ := import_database(broken, target) {
		assert false, 'une base illisible doit être signalée'
	}
	assert !os.exists(target)
}

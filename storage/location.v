module storage

import db.sqlite
import i18n
import os

const database_name = 'voodoo.db'

// user_database_path returns the fixed location of the database. On first start, it
// copies there the one Voodoo used to keep in the folder it was launched from.
pub fn user_database_path() !string {
	path := os.join_path(os.data_dir(), 'voodoo', database_name)
	for dir in [os.getwd(), os.dir(os.executable())] {
		if import_database(os.join_path(dir, database_name), path)! {
			println('Database imported from ${dir}; the original is no longer used.')
			break
		}
	}
	return path
}

// import_database copies `source` to `target`, unless `target` already exists or
// `source` is not a Voodoo database. The original is not modified.
fn import_database(source string, target string) !bool {
	os.mkdir_all(os.dir(target))!
	if os.exists(target) || !os.is_file(source) {
		return false
	}
	mut old := sqlite.connect(source)!
	defer {
		old.close() or {}
	}
	tables := old.exec("SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('accounts', 'emails', 'settings');") or {
		return error(i18n.tr('{0} is unreadable: {1}', source, err.str()))
	}
	if tables.len != 3 {
		return false
	}
	// The copy only takes its name once complete. VACUUM INTO stays consistent even
	// if another Voodoo window is open.
	partial := '${target}.${os.getpid()}.part'
	defer {
		os.rm(partial) or {}
	}
	old.exec_param('VACUUM INTO ?;', partial) or {
		return error(i18n.tr('could not copy {0}: {1}', source, err.str()))
	}
	forget_search_index(partial)!
	os.chmod(partial, 0o600)!
	os.rename(partial, target)!
	return true
}

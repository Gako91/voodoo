module storage

import db.sqlite
import os

const database_name = 'voodoo.db'

// user_database_path renvoie l'emplacement fixe de la base. Au premier
// démarrage, il y copie celle que Voodoo rangeait dans le dossier de lancement.
pub fn user_database_path() !string {
	path := os.join_path(os.data_dir(), 'voodoo', database_name)
	for dir in [os.getwd(), os.dir(os.executable())] {
		if import_database(os.join_path(dir, database_name), path)! {
			println('Base reprise de ${dir} ; l’original n’est plus utilisé.')
			break
		}
	}
	return path
}

// import_database copie `source` vers `target`, sauf si `target` existe déjà ou
// si `source` n'est pas une base de Voodoo. L'original n'est pas modifié.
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
		return error('${source} est illisible : ${err}')
	}
	if tables.len != 3 {
		return false
	}
	// La copie ne prend son nom qu'une fois complète. VACUUM INTO reste
	// cohérent même si une autre fenêtre de Voodoo est ouverte.
	partial := '${target}.${os.getpid()}.part'
	defer {
		os.rm(partial) or {}
	}
	old.exec_param('VACUUM INTO ?;', partial) or {
		return error('copie de ${source} impossible : ${err}')
	}
	forget_search_index(partial)!
	os.chmod(partial, 0o600)!
	os.rename(partial, target)!
	return true
}

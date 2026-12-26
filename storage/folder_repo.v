module storage

import domain

// FolderRepository conserve les dossiers et y range ce que dit le serveur.
pub struct FolderRepository {
pub mut:
	db &Database
}

pub fn new_folder_repository(db &Database) FolderRepository {
	return FolderRepository{
		db: db
	}
}

pub fn (mut r FolderRepository) list_folders() ![]domain.Folder {
	mut folders := []domain.Folder{}
	for row in r.db.db.exec('SELECT id, account_id, name, folder_type, remote_path, uid_validity, is_synced, has_older, holds_all, is_view FROM folders;')! {
		v := row.vals
		folders << domain.Folder{
			id:           v[0]
			account_id:   v[1]
			name:         v[2]
			folder_type:  domain.FolderType.from_string(v[3]) or { domain.FolderType.custom }
			remote_path:  v[4]
			uid_validity: v[5].u32()
			is_synced:    v[6] == '1'
			has_older:    v[7] == '1'
			holds_all:    v[8] == '1'
			is_view:      v[9] == '1'
		}
	}
	// Dossiers usuels d'abord, puis les autres par ordre alphabétique.
	folders.sort_with_compare(fn (a &domain.Folder, b &domain.Folder) int {
		if a.folder_type != b.folder_type {
			return int(a.folder_type) - int(b.folder_type)
		}
		return compare_strings(a.name.to_lower(), b.name.to_lower())
	})
	return folders
}

pub fn (mut r FolderRepository) save_folder(f domain.Folder) ! {
	// L'état de synchronisation d'un dossier déjà connu est conservé.
	r.db.db.exec_param_many('INSERT INTO folders (id, account_id, name, folder_type, remote_path, holds_all, is_view) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET name = excluded.name, folder_type = excluded.folder_type, holds_all = excluded.holds_all, is_view = excluded.is_view;', [
		f.id,
		f.account_id,
		f.name,
		f.folder_type.str(),
		f.remote_path,
		flag(f.holds_all),
		flag(f.is_view),
	])!
}

// known renvoie ce que la base contient déjà d'un dossier.
pub fn (mut r FolderRepository) known(folder_id string) !domain.KnownMailbox {
	rows := r.db.db.exec_param('SELECT uid_validity FROM folders WHERE id = ?;', folder_id)!
	if rows.len == 0 {
		return domain.KnownMailbox{}
	}
	mut uids := []u32{}
	mut apart := []u32{}
	for row in r.db.db.exec_param('SELECT uid, is_apart FROM emails WHERE folder_id = ?;', folder_id)! {
		if row.vals[1] == '1' {
			apart << row.vals[0].u32()
		} else {
			uids << row.vals[0].u32()
		}
	}
	return domain.KnownMailbox{
		uid_validity: rows[0].vals[0].u32()
		uids:         uids
		apart:        apart
	}
}

// apply_snapshot enregistre une synchronisation, en tout ou rien.
pub fn (mut r FolderRepository) apply_snapshot(snapshot domain.AccountSnapshot) ! {
	r.db.transaction('apply_snapshot', fn [mut r, snapshot] () ! {
		r.replace_folders(snapshot)!
		for update in snapshot.updates {
			r.apply_update(update)!
		}
	})!
}

fn (mut r FolderRepository) replace_folders(snapshot domain.AccountSnapshot) ! {
	ids := snapshot.folders.map(it.id)
	for row in r.db.db.exec_param('SELECT id FROM folders WHERE account_id = ?;', snapshot.account_id)! {
		if row.vals[0] !in ids {
			r.db.db.exec_param('DELETE FROM emails WHERE folder_id = ?;', row.vals[0])!
			r.db.db.exec_param('DELETE FROM folders WHERE id = ?;', row.vals[0])!
		}
	}
	for folder in snapshot.folders {
		r.save_folder(folder)!
	}
}

fn (mut r FolderRepository) apply_update(update domain.MailboxUpdate) ! {
	if r.known(update.folder_id)!.uid_validity != update.uid_validity {
		// Le serveur a renuméroté : les anciens UID ne désignent plus rien.
		r.db.db.exec_param('DELETE FROM emails WHERE folder_id = ?;', update.folder_id)!
	}
	present := r.save_flags(update.folder_id, update.flags)!
	known := r.known(update.folder_id)!
	for uids in [known.uids, known.apart] {
		for uid in uids {
			if uid >= update.first_uid && uid !in present {
				r.delete_message(update.folder_id, uid)!
			}
		}
	}
	mut mails := new_mail_repository(r.db)
	for email in update.emails {
		mails.save_email(email)!
	}
	r.db.db.exec_param_many('UPDATE folders SET uid_validity = ?, is_synced = 1, has_older = ? WHERE id = ?;', [
		update.uid_validity.str(),
		flag(update.has_older),
		update.folder_id,
	])!
}

fn (mut r FolderRepository) delete_message(folder_id string, uid u32) ! {
	r.db.db.exec_param2('DELETE FROM emails WHERE folder_id = ? AND uid = ?;', folder_id, uid.str())!
}

// save_flags met à jour l'état des messages et renvoie ceux qui existent encore.
fn (mut r FolderRepository) save_flags(folder_id string, flags []domain.MessageFlags) !map[u32]bool {
	mut present := map[u32]bool{}
	for f in flags {
		present[f.uid] = true
		// Un message lu ici le reste, même si le serveur l'ignore.
		r.db.db.exec_param_many("UPDATE emails SET is_read = max(CAST(? AS INTEGER), read_here), read_here = CASE WHEN ? = '1' THEN 0 ELSE read_here END, is_flagged = ? WHERE folder_id = ? AND uid = ?;", [
			flag(f.is_read),
			flag(f.is_read),
			flag(f.is_flagged),
			folder_id,
			f.uid.str(),
		])!
	}
	return present
}

// apply_found garde les résultats d'une recherche, à part des messages reçus.
pub fn (mut r FolderRepository) apply_found(found domain.FoundMail) ! {
	r.db.transaction('apply_found', fn [mut r, found] () ! {
		for mailbox in found.mailboxes {
			r.apply_found_mailbox(mailbox)!
		}
	})!
}

fn (mut r FolderRepository) apply_found_mailbox(found domain.FoundMailbox) ! {
	folder_id := found.folder.id
	r.save_folder(found.folder)!
	if r.known(folder_id)!.uid_validity != found.uid_validity {
		// Dossier encore jamais lu, ou renuméroté : il sera relu à son ouverture.
		r.db.db.exec_param('DELETE FROM emails WHERE folder_id = ?;', folder_id)!
		r.db.db.exec_param2('UPDATE folders SET uid_validity = ?, is_synced = 0 WHERE id = ?;',
			found.uid_validity.str(), folder_id)!
	}
	present := r.save_flags(folder_id, found.flags)!
	known := r.known(folder_id)!
	for uid in found.checked {
		if uid !in present {
			r.delete_message(folder_id, uid)!
		}
	}
	mut mails := new_mail_repository(r.db)
	for email in found.emails {
		// Une réception a pu l'apporter pendant la recherche.
		if email.uid !in known.uids && email.uid !in known.apart {
			mails.save_email(domain.Email{ ...email, is_apart: true })!
		}
	}
}

// mark_stale fait relire le dossier à sa prochaine ouverture.
pub fn (mut r FolderRepository) mark_stale(folder_id string) ! {
	r.db.db.exec_param('UPDATE folders SET is_synced = 0 WHERE id = ?;', folder_id)!
}

// delete_account_mail oublie la copie locale du courrier d'un compte.
pub fn (mut r FolderRepository) delete_account_mail(account_id string) ! {
	r.db.db.exec_param('DELETE FROM emails WHERE account_id = ?;', account_id)!
	r.db.db.exec_param('DELETE FROM folders WHERE account_id = ?;', account_id)!
}

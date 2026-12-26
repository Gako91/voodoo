module app

import domain

// all_inboxes_id désigne la vue qui réunit les réceptions de tous les comptes.
pub const all_inboxes_id = '*'
const all_inboxes_setting = 'all_inboxes'

pub fn (s AppState) shows_all_inboxes() bool {
	return s.selected_folder_id == all_inboxes_id
}

pub fn (s AppState) inboxes() []domain.Folder {
	return s.folders.filter(it.folder_type == .inbox)
}

// has_all_inboxes : avec une seule réception, la vue commune n'apporterait rien.
pub fn (s AppState) has_all_inboxes() bool {
	return s.inboxes().len > 1
}

// read_folder est le dossier à lire pour ce compte, en plus de sa réception.
fn (s AppState) read_folder(account domain.Account) string {
	if !s.shows_all_inboxes() {
		return s.selected_folder_id
	}
	for folder in s.inboxes() {
		if folder.account_id == account.id {
			return folder.id
		}
	}
	return ''
}

// remember_all_inboxes rouvre la vue commune au prochain démarrage.
fn (mut a App) remember_all_inboxes() ! {
	choice := if a.state.shows_all_inboxes() { 'on' } else { 'off' }
	if a.db.get_setting(all_inboxes_setting)! != choice {
		a.db.set_setting(all_inboxes_setting, choice)!
	}
}

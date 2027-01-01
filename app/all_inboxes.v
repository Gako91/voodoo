module app

import domain

// all_inboxes_id stands for the view that gathers the inboxes of every account.
pub const all_inboxes_id = '*'
const all_inboxes_setting = 'all_inboxes'

pub fn (s AppState) shows_all_inboxes() bool {
	return s.selected_folder_id == all_inboxes_id
}

pub fn (s AppState) inboxes() []domain.Folder {
	return s.folders.filter(it.folder_type == .inbox)
}

// has_all_inboxes: with a single inbox, the common view would add nothing.
pub fn (s AppState) has_all_inboxes() bool {
	return s.inboxes().len > 1
}

// read_folder is the folder to read for this account, besides its inbox.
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

// remember_all_inboxes reopens the common view at the next start.
fn (mut a App) remember_all_inboxes() ! {
	choice := if a.state.shows_all_inboxes() { 'on' } else { 'off' }
	if a.db.get_setting(all_inboxes_setting)! != choice {
		a.db.set_setting(all_inboxes_setting, choice)!
	}
}

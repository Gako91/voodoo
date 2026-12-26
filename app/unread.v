module app

import domain

// unread_account est le compte dont la liste des messages non lus est affichée.
pub fn (s AppState) unread_account() ?domain.Account {
	if !s.unread_only {
		return none
	}
	folder := s.selected_folder() or { return none }
	return s.account(folder.account_id)
}

// shows_unread : une recherche passe devant cette liste sans la fermer.
pub fn (s AppState) shows_unread() bool {
	return s.unread_only && !s.is_searching()
}

// open_unread liste les messages non lus du compte affiché. Voodoo n'a reçu
// qu'une partie du courrier : les autres sont demandés au serveur.
fn (mut a App) open_unread() {
	if a.state.selected_folder() == none {
		return
	}
	a.state.set_view(.mail)
	a.leave_search()
	a.state.unread_only = true
	a.state.list_limit = emails_per_page
	a.state.selected_email_id = ''
	a.refresh_unread()
}

fn (mut a App) leave_unread() {
	a.state.unread_only = false
	a.state.kept_unread = []
}

// refresh_unread interroge à nouveau le serveur, et retire ce qui a été lu.
fn (mut a App) refresh_unread() {
	if !a.state.shows_unread() {
		return
	}
	a.state.kept_unread = if a.state.selected_email_id in a.state.kept_unread {
		[a.state.selected_email_id]
	} else {
		[]string{}
	}
	account := a.state.unread_account() or { return }
	if account.incoming.host != '' {
		a.state.server_search = .wanted
		a.state.server_failure = ''
	}
}

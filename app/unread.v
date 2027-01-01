module app

import domain

// unread_account is the account whose list of unread messages is shown.
pub fn (s AppState) unread_account() ?domain.Account {
	if !s.unread_only {
		return none
	}
	folder := s.selected_folder() or { return none }
	return s.account(folder.account_id)
}

// shows_unread: a search takes precedence over this list without closing it.
pub fn (s AppState) shows_unread() bool {
	return s.unread_only && !s.is_searching()
}

// open_unread lists the unread messages of the account shown. Voodoo has only
// received part of the mail: the server is asked for the others.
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

// refresh_unread queries the server again, and removes what has been read.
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

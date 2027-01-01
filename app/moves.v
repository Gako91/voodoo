module app

import domain
import i18n
import storage

// trash_for returns the trash folder this message goes to, or none if it would be
// erased for good: it is already there, or the account has none.
pub fn (s AppState) trash_for(email domain.Email) ?domain.Folder {
	for folder in s.folders {
		if folder.account_id == email.account_id && folder.folder_type == .trash {
			return if folder.id == email.folder_id { none } else { folder }
		}
	}
	return none
}

// can_move tells whether the message can be moved or deleted on a server.
pub fn (s AppState) can_move(email domain.Email) bool {
	account := s.account(email.account_id) or { return false }
	return account.incoming.host != ''
}

pub fn (s AppState) wants_move() bool {
	return s.moves.len > 0 && s.moving == 0
}

fn (s AppState) is_moved(email_id string) bool {
	return s.moves.any(it.email_id == email_id)
}

fn (mut a App) delete_opened() ! {
	email := a.state.opened_email or { return }
	a.queue_move(email, a.state.trash_for(email))!
}

fn (mut a App) move_opened(folder_id string) ! {
	email := a.state.opened_email or { return }
	for folder in a.state.folders {
		if folder.id == folder_id && folder.account_id == email.account_id
			&& folder.id != email.folder_id {
			a.queue_move(email, folder)!
			return
		}
	}
	return error(i18n.tr('This folder no longer exists'))
}

// queue_move hides the message and queues its request. The local copy is only
// erased once the server agrees.
fn (mut a App) queue_move(email domain.Email, target ?domain.Folder) ! {
	account := a.state.account(email.account_id) or {
		return error(i18n.tr('This account no longer exists'))
	}
	if account.incoming.host == '' {
		return error(i18n.tr('This account has no IMAP server'))
	}
	for folder in a.state.folders {
		if folder.id == email.folder_id && !a.state.is_moved(email.id) {
			a.state.moves << domain.MoveRequest{
				account:  account
				folder:   folder
				email_id: email.id
				uid:      email.uid
				is_read:  email.is_read
				target:   target
			}
			a.state.selected_email_id = ''
		}
	}
}

// take_moves hands over all the pending requests, one batch at a time.
pub fn (mut a App) take_moves() []domain.MoveRequest {
	if !a.state.wants_move() {
		return []
	}
	a.state.moving = a.state.moves.len
	return a.state.moves.clone()
}

// finish_moves forgets the messages the server has moved; the others reappear in
// the list.
pub fn (mut a App) finish_moves(done []string, errors []string) {
	finished := a.state.moves[..a.state.moving].clone()
	a.state.moves = a.state.moves[a.state.moving..].clone()
	a.state.moving = 0
	mut failures := errors.clone()
	mut mails := storage.new_mail_repository(&a.db)
	for request in finished {
		if request.email_id !in done {
			continue
		}
		mails.delete_email(request.email_id) or { failures << err.msg() }
		if target := request.target {
			a.read_again(target.id) or { failures << err.msg() }
		}
	}
	if failures.len > 0 {
		a.state.set_error(i18n.tr('Message not moved or not deleted: {0}', failures.join(' · ')))
	}
}

// read_again has a folder modified on the server read again: at once if it is
// shown, otherwise the next time it is opened.
fn (mut a App) read_again(folder_id string) ! {
	mut repo := storage.new_folder_repository(&a.db)
	repo.mark_stale(folder_id)!
	for mut folder in a.state.folders {
		if folder.id == folder_id {
			folder.is_synced = false
		}
	}
	if folder_id == a.state.selected_folder_id || a.state.shows_all_inboxes() {
		a.request_sync()
	}
}

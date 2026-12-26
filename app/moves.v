module app

import domain
import storage

// trash_for renvoie la corbeille où part ce message, ou none s'il serait effacé
// définitivement : il y est déjà, ou le compte n'en a pas.
pub fn (s AppState) trash_for(email domain.Email) ?domain.Folder {
	for folder in s.folders {
		if folder.account_id == email.account_id && folder.folder_type == .trash {
			return if folder.id == email.folder_id { none } else { folder }
		}
	}
	return none
}

// can_move indique si le message peut être déplacé ou supprimé sur un serveur.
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
	return error("Ce dossier n'existe plus")
}

// queue_move masque le message et met sa demande en attente. La copie locale
// n'est effacée qu'une fois le serveur d'accord.
fn (mut a App) queue_move(email domain.Email, target ?domain.Folder) ! {
	account := a.state.account(email.account_id) or { return error("Ce compte n'existe plus") }
	if account.incoming.host == '' {
		return error("Ce compte n'a pas de serveur IMAP")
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

// take_moves remet toutes les demandes en attente, un seul lot à la fois.
pub fn (mut a App) take_moves() []domain.MoveRequest {
	if !a.state.wants_move() {
		return []
	}
	a.state.moving = a.state.moves.len
	return a.state.moves.clone()
}

// finish_moves oublie les messages que le serveur a déplacés ; les autres
// réapparaissent dans la liste.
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
		a.state.set_error('Message non déplacé ou non supprimé : ${failures.join(' · ')}')
	}
}

// read_again fait relire un dossier modifié sur le serveur : aussitôt s'il est
// affiché, sinon à sa prochaine ouverture.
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

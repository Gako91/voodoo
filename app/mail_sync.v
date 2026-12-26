module app

import domain
import storage
import sync_engine
import time

pub fn (s AppState) receives_mail() bool {
	return s.accounts.any(it.incoming.host != '')
}

// request_sync demande une synchronisation, faite ensuite en arrière-plan.
pub fn (mut a App) request_sync() {
	if a.state.receives_mail() {
		a.state.sync_pending = true
	}
}

// wants_sync et wants_mark s'excluent : un état lu sur le serveur avant le
// marquage, mais enregistré après, ferait redevenir le message non lu. Il en va
// de même d'une recherche sur le serveur.
pub fn (s AppState) wants_sync() bool {
	return s.sync_pending && !s.is_syncing && !s.is_marking
}

pub fn (s AppState) wants_mark() bool {
	return s.mark_pending && !s.is_syncing && !s.is_marking && !s.is_searching_server
}

// take_sync_requests remet la synchronisation en attente, une seule à la fois.
pub fn (mut a App) take_sync_requests() ![]sync_engine.MailRequest {
	if !a.state.wants_sync() {
		return []
	}
	a.state.sync_pending = false
	mut repo := storage.new_folder_repository(&a.db)
	mut requests := []sync_engine.MailRequest{}
	for account in a.state.accounts {
		if account.incoming.host == '' {
			continue
		}
		mut known := map[string]domain.KnownMailbox{}
		for folder in a.state.folders {
			if folder.account_id == account.id
				&& (folder.folder_type == .inbox || folder.id == a.state.selected_folder_id) {
				known[folder.id] = repo.known(folder.id)!
			}
		}
		requests << sync_engine.MailRequest{
			account:    account
			folder_id:  a.state.read_folder(account)
			load_older: a.state.wants_older()
			known:      known
		}
	}
	a.state.loading_older = if a.state.wants_older() { a.state.older_folder } else { '' }
	a.state.older_folder = ''
	a.state.is_syncing = requests.len > 0
	return requests
}

// finish_sync enregistre ce qui a été reçu ; `errors` décrit les échecs.
pub fn (mut a App) finish_sync(snapshots []domain.AccountSnapshot, errors []string) {
	a.state.is_syncing = false
	a.state.loading_older = ''
	mut failures := errors.clone()
	mut repo := storage.new_folder_repository(&a.db)
	for snapshot in snapshots {
		// Le compte a pu être supprimé, ou changer de boîte, entre-temps.
		account := a.state.account(snapshot.account_id) or { continue }
		if !account.incoming.same_mailbox(snapshot.source) {
			continue
		}
		arrivals := a.arrivals(snapshot) or { [] }
		repo.apply_snapshot(snapshot) or {
			failures << err.msg()
			continue
		}
		a.state.arrivals << arrivals
	}
	a.state.sync_error = failures.join(' · ')
	if failures.len == 0 {
		a.state.synced_at = time.now().hhmm()
		// Le serveur répond : les lectures pas encore signalées sont retentées.
		mut mails := storage.new_mail_repository(&a.db)
		unsent := mails.unsent_reads() or { [] }
		a.state.mark_pending = unsent.len > 0
	}
}

fn (s AppState) wants_older() bool {
	return s.older_folder != '' && s.older_folder == s.selected_folder_id
}

// can_load_more indique s'il reste des messages, dans la base ou sur le serveur.
pub fn (s AppState) can_load_more() bool {
	if s.is_searching() || s.unread_only {
		return s.more_local
	}
	if s.shows_all_inboxes() {
		return s.more_local || (s.receives_mail() && s.inboxes().any(it.has_older))
	}
	folder := s.selected_folder() or { return false }
	return s.more_local || (folder.has_older && s.receives_mail())
}

pub fn (s AppState) is_loading_older() bool {
	return !s.is_searching() && !s.unread_only && (s.wants_older() || (s.loading_older != '' && s.loading_older == s.selected_folder_id))
}

// load_more allonge la liste, et ne s'adresse au serveur que si la base n'a plus
// rien à montrer.
fn (mut a App) load_more() {
	if !a.state.can_load_more() || a.state.is_loading_older() {
		return
	}
	a.state.list_limit += emails_per_page
	if !a.state.more_local {
		a.state.older_folder = a.state.selected_folder_id
		a.request_sync()
	}
}

fn (mut a App) open_folder(id string) {
	a.state.set_view(.mail)
	a.state.selected_folder_id = id
	a.leave_search()
	a.leave_unread()
	a.state.list_limit = emails_per_page
	a.state.selected_email_id = ''
	a.remember_all_inboxes() or { a.state.set_error(err.msg()) }
	shown := if a.state.shows_all_inboxes() {
		a.state.inboxes()
	} else {
		a.state.folders.filter(it.id == id)
	}
	if shown.any(!it.is_synced) {
		a.request_sync()
	}
}

// reload_folders garde un dossier valide sélectionné, la réception par défaut.
fn (mut a App) reload_folders() ! {
	mut repo := storage.new_folder_repository(&a.db)
	a.state.folders = repo.list_folders()!
	if a.state.shows_all_inboxes() && a.state.has_all_inboxes() {
		return
	}
	if a.state.selected_folder() == none {
		// Le compte affiché a pu disparaître avec son dossier.
		if a.state.unread_only {
			a.leave_unread()
			a.leave_search()
		}
		a.state.selected_folder_id = if a.state.folders.len > 0 {
			a.state.folders[0].id
		} else {
			''
		}
	}
}

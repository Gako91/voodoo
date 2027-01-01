module app

import domain
import storage
import sync_engine

pub enum ServerSearch {
	idle
	wanted // requested, or in progress
	done
}

// SearchJob is a search to run; `number` tells it apart from a more recent one.
pub struct SearchJob {
pub:
	number   int
	requests []sync_engine.SearchRequest
}

pub fn (s AppState) is_searching() bool {
	return s.search != ''
}

// find_mail searches all the folders already received; an empty text returns to the
// list.
fn (mut a App) find_mail(text string) {
	a.state.set_view(.mail)
	a.leave_search()
	a.state.search = text.trim_space()
	a.state.list_limit = emails_per_page
	a.state.selected_email_id = ''
	a.refresh_unread()
}

fn (mut a App) leave_search() {
	a.state.search = ''
	a.state.search_number++
	a.state.server_search = .idle
	a.state.server_has_more = false
	a.state.server_failure = ''
	a.state.found_ids = []
}

// can_search_server tells whether there is anything left to ask the server.
pub fn (s AppState) can_search_server() bool {
	has_query := s.shows_unread() || domain.search_words(s.search).len > 0
	return has_query && s.receives_mail()
		&& (s.server_search == .idle || (s.server_search == .done && (s.server_has_more || s.server_failure != '')))
}

fn (mut a App) search_server() {
	if a.state.can_search_server() {
		a.state.server_search = .wanted
		a.state.server_failure = ''
	}
}

// wants_server_search waits, like wants_sync, for the end of a marking.
pub fn (s AppState) wants_server_search() bool {
	return s.server_search == .wanted && !s.is_searching_server && !s.is_marking
}

// expects_search tells whether this search is still shown.
pub fn (s AppState) expects_search(number int) bool {
	return s.server_search == .wanted && s.search_number == number
}

pub fn (mut a App) take_search() !SearchJob {
	if !a.state.wants_server_search() {
		return SearchJob{}
	}
	mut folders := storage.new_folder_repository(&a.db)
	mut mails := storage.new_mail_repository(&a.db)
	mut requests := []sync_engine.SearchRequest{}
	query := domain.MailQuery{
		words:     domain.search_words(a.state.search)
		is_unread: a.state.shows_unread()
	}
	mut accounts := a.state.accounts.clone()
	if query.is_unread {
		shown := a.state.unread_account() or { domain.Account{} }
		accounts = accounts.filter(it.id == shown.id)
	}
	for account in accounts {
		if account.incoming.host == '' {
			continue
		}
		mut known := map[string]domain.KnownMailbox{}
		for folder in a.state.folders {
			if folder.account_id == account.id {
				known[folder.id] = folders.known(folder.id)!
			}
		}
		requests << sync_engine.SearchRequest{
			account:     account
			query:       query
			known:       known
			message_ids: mails.message_ids(account.id)!
		}
	}
	a.state.is_searching_server = true
	return SearchJob{
		number:   a.state.search_number
		requests: requests
	}
}

// finish_search keeps the messages found, even if the search was left.
pub fn (mut a App) finish_search(number int, results []domain.FoundMail, errors []string) {
	a.state.is_searching_server = false
	mut failures := errors.clone()
	mut ids := []string{}
	mut has_more := false
	mut repo := storage.new_folder_repository(&a.db)
	for found in results {
		// The account may have been deleted, or changed mailboxes, in the meantime.
		account := a.state.account(found.account_id) or { continue }
		if !account.incoming.same_mailbox(found.source) {
			continue
		}
		repo.apply_found(found) or {
			failures << err.msg()
			continue
		}
		failures << found.failures.map('${account.email_address}, ${it}')
		has_more = has_more || found.has_more
		for mailbox in found.mailboxes {
			ids << mailbox.matches.map('${mailbox.folder.id}#${it}')
		}
	}
	if a.state.expects_search(number) {
		a.state.server_search = .done
		a.state.server_has_more = has_more
		a.state.server_failure = failures.join(' · ')
		a.state.found_ids = ids
	}
}

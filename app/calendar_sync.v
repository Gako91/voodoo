module app

import domain
import storage
import sync_engine

pub fn (s AppState) reads_calendars() bool {
	return s.accounts.any(it.caldav_url != '')
}

// reads_contacts indique qu'un compte au moins a ses contacts en ligne.
pub fn (s AppState) reads_contacts() bool {
	return s.accounts.any(it.contacts_url() != '')
}

fn (s AppState) reads_online() bool {
	return s.reads_calendars() || s.reads_contacts()
}

// request_calendar_sync demande la lecture des agendas et des contacts en ligne.
fn (mut a App) request_calendar_sync() {
	if a.state.reads_online() {
		a.state.calendar_pending = true
	}
}

pub fn (s AppState) wants_calendar_sync() bool {
	return s.calendar_pending && !s.calendar_syncing
}

// take_calendar_requests remet la lecture en attente, une seule à la fois.
pub fn (mut a App) take_calendar_requests() ![]sync_engine.CalendarRequest {
	if !a.state.wants_calendar_sync() {
		return []
	}
	a.state.calendar_pending = false
	mut repo := storage.new_calendar_repository(&a.db)
	known := repo.list_calendars()!
	mut contacts := storage.new_contact_repository(&a.db)
	books := contacts.list_books()!
	mut requests := []sync_engine.CalendarRequest{}
	for account in a.state.accounts {
		if account.caldav_url != '' || account.carddav_url != '' {
			requests << sync_engine.CalendarRequest{
				account:     account
				known:       known.filter(it.account_id == account.id)
				known_books: books.filter(it.account_id == account.id)
			}
		}
	}
	a.state.calendar_syncing = requests.len > 0
	a.state.edits_at_reading = a.state.online_edits
	return requests
}

// finish_calendar_sync enregistre ce qui a été lu ; `errors` décrit les échecs.
pub fn (mut a App) finish_calendar_sync(snapshots []domain.CalendarSnapshot, books []domain.BooksSnapshot, errors []string) {
	a.state.calendar_syncing = false
	if a.state.is_saving_online() || a.state.online_edits != a.state.edits_at_reading {
		// Cette lecture effacerait ce qui vient d'être modifié : on recommence.
		a.request_calendar_sync()
		return
	}
	mut failures := errors.clone()
	mut skipped := []string{}
	mut repo := storage.new_calendar_repository(&a.db)
	mut contacts := storage.new_contact_repository(&a.db)
	for snapshot in snapshots {
		// Le compte a pu être supprimé, ou changer d'agenda, entre-temps.
		account := a.state.account(snapshot.account_id) or { continue }
		if account.caldav_url != snapshot.source_url
			|| account.outgoing.username != snapshot.username {
			continue
		}
		repo.apply_snapshot(snapshot) or {
			failures << err.msg()
			continue
		}
		if found := snapshot.contacts {
			contacts.replace_contacts(account.id, found) or { failures << err.msg() }
		}
		for update in snapshot.updates {
			skipped << update.skipped
		}
	}
	for snapshot in books {
		account := a.state.account(snapshot.account_id) or { continue }
		if account.carddav_url == snapshot.source_url
			&& account.outgoing.username == snapshot.username {
			contacts.apply_books(snapshot) or { failures << err.msg() }
		}
	}
	a.state.calendar_error = failures.join(' · ')
	if skipped.len > 0 {
		a.state.set_error('Répétition non prise en charge, seule la première date est affichée : ${skipped.join(', ')}')
	}
}

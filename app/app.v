module app

import domain
import i18n
import storage
import time

// local_id owns the contacts and events created in Voodoo.
pub const local_id = 'local'

pub struct App {
pub mut:
	state AppState
	db    storage.Database
mut:
	// Last draft written to the database.
	saved_draft domain.Draft
}

pub fn new_application(db_path string) !App {
	mut db := storage.open_database(db_path)!
	theme := db.get_setting('theme')!
	mut application := App{
		state: new_app_state()
		db:    db
	}
	application.state.notifies = db.get_setting('notifications')! != 'off'
	application.state.language = db.get_setting('language')!
	application.state.theme = Theme.from_string(theme) or { Theme.system }
	application.state.draft = db.load_draft() or {
		eprintln('Unreadable draft: ${err}')
		domain.Draft{}
	}
	application.saved_draft = application.state.draft
	application.reload_accounts()!
	if db.get_setting(all_inboxes_setting)! == 'on' {
		application.state.selected_folder_id = all_inboxes_id
	}
	application.reload_view()!
	return application
}

// reload_view reads again from the database what the current view shows.
pub fn (mut a App) reload_view() ! {
	mut mails := storage.new_mail_repository(&a.db)
	a.reload_folders()!
	a.state.unread = mails.unread_counts()!
	match a.state.current_view {
		.mail {
			mut emails := if a.state.is_searching() {
				mails.search_emails(a.state.search, a.state.found_ids, a.state.list_limit + 1)!
			} else if account := a.state.unread_account() {
				mails.list_unread(account.id, a.state.kept_unread, a.state.list_limit + 1)!
			} else if a.state.shows_all_inboxes() {
				mails.list_inboxes(a.state.list_limit + 1)!
			} else {
				mails.list_emails(a.state.selected_folder_id, a.state.list_limit + 1)!
			}
			a.state.more_local = emails.len > a.state.list_limit
			if a.state.more_local {
				emails.trim(a.state.list_limit)
			}
			mut contacts := storage.new_contact_repository(&a.db)
			a.state.known_addresses = contacts.known_addresses()!
			a.state.emails = emails.filter(!a.state.is_moved(it.id))
			// The open message may have disappeared from the server.
			a.state.opened_email = none
			if a.state.selected_email_id != '' {
				if email := mails.get_email_by_id(a.state.selected_email_id) {
					a.state.opened_email = email
				} else {
					a.state.selected_email_id = ''
				}
			}
		}
		.calendar {
			mut events := storage.new_calendar_repository(&a.db)
			// The grid extends at most six days beyond the month.
			first := time.new(year: a.state.month.year, month: a.state.month.month, day: 1)
			a.state.events = events.list_events(first.add_days(-7), first.add_days(38))!
			now := time.now()
			today := time.new(year: now.year, month: now.month, day: now.day)
			a.state.upcoming = events.upcoming(today, max_upcoming_events)!
			a.state.calendars = events.list_calendars()!
		}
		.contacts {
			mut contacts := storage.new_contact_repository(&a.db)
			a.state.contacts = contacts.list_all()!
			a.state.books = contacts.list_books()!
		}
		else {}
	}
}

// save_draft saves the draft if it has changed.
pub fn (mut a App) save_draft() ! {
	if a.state.draft != a.saved_draft {
		a.db.save_draft(a.state.draft) or {
			return error(i18n.tr('Draft not saved: {0}', err.str()))
		}
		a.saved_draft = a.state.draft
	}
}

pub fn (mut a App) close() {
	a.db.close()
}

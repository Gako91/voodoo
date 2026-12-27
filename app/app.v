module app

import domain
import storage
import time

// local_id rattache les contacts et événements créés dans Voodoo.
pub const local_id = 'local'

pub struct App {
pub mut:
	state AppState
	db    storage.Database
mut:
	// Dernier brouillon écrit dans la base.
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
	application.state.theme = Theme.from_string(theme) or { Theme.system }
	application.state.draft = db.load_draft() or {
		eprintln('Brouillon illisible : ${err}')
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

// reload_view relit dans la base ce que la vue courante affiche.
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
			// Le message ouvert a pu disparaître du serveur.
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
			// La grille déborde du mois de six jours au plus.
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

// save_draft enregistre le brouillon s'il a changé.
pub fn (mut a App) save_draft() ! {
	if a.state.draft != a.saved_draft {
		a.db.save_draft(a.state.draft) or { return error('Brouillon non enregistré : ${err}') }
		a.saved_draft = a.state.draft
	}
}

pub fn (mut a App) close() {
	a.db.close()
}

module app

import storage

// local_id rattache les contacts et événements créés dans Voodoo.
pub const local_id = 'local'

pub struct App {
pub mut:
	state AppState
	db    storage.Database
}

pub fn new_application(db_path string) !App {
	mut db := storage.open_database(db_path)!
	theme := db.get_setting('theme')!
	mut application := App{
		state: new_app_state()
		db:    db
	}
	application.state.theme = Theme.from_string(theme) or { Theme.system }
	application.reload_accounts()!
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
			a.state.emails = mails.list_emails(a.state.selected_folder_id)!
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
			a.state.events = events.list_events(local_id)!
		}
		.contacts {
			mut contacts := storage.new_contact_repository(&a.db)
			a.state.contacts = contacts.list_contacts(local_id)!
		}
		else {}
	}
}

pub fn (mut a App) close() {
	a.db.close()
}

module app

pub enum CommandType {
	refresh_all
	send_email
	sync_calendar
	sync_contacts
	change_view
	quit
}

pub struct Command {
pub:
	kind    CommandType
	payload string
}

pub fn execute_command(mut application App, cmd Command) ! {
	match cmd.kind {
		.refresh_all {
			application.state.set_status('Synchronisation en cours...')
		}
		.change_view {
			match cmd.payload {
				'mail' { application.state.set_view(.mail) }
				'calendar' { application.state.set_view(.calendar) }
				'contacts' { application.state.set_view(.contacts) }
				'settings' { application.state.set_view(.settings) }
				else {}
			}
		}
		.quit {
			application.state.set_status('Fermeture...')
		}
		else {
			application.state.set_status('Commande exécutée : ${cmd.kind}')
		}
	}
}

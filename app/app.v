module app

import storage

pub struct App {
pub mut:
	state AppState
	db    storage.Database
}

pub fn new_application(db_path string) !App {
	mut db := storage.open_database(db_path)!
	return App{
		state: new_app_state()
		db:    db
	}
}

pub fn (mut a App) run() ! {
	a.state.set_status('Application initialisée')
}

pub fn (mut a App) close() {
	a.db.close()
}

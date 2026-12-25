module app

import domain

pub enum ViewMode {
	mail
	calendar
	contacts
	settings
}

pub struct AppState {
pub mut:
	current_view        ViewMode
	active_account_id   string
	selected_folder_id  string
	selected_email_id   string
	selected_contact_id string
	selected_event_id   string
	accounts            []domain.Account
	is_busy             bool
	status_message      string
}

pub fn new_app_state() AppState {
	return AppState{
		current_view:   .mail
		is_busy:        false
		status_message: 'Prêt'
	}
}

pub fn (mut s AppState) set_view(mode ViewMode) {
	s.current_view = mode
}

pub fn (mut s AppState) set_status(msg string) {
	s.status_message = msg
}

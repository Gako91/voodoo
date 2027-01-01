module app

import domain
import time

// Beyond this, "Load more" extends the list.
const emails_per_page = 300
const max_upcoming_events = 20

pub enum ViewMode {
	mail
	compose
	calendar
	contacts
	settings
}

pub enum NoticeKind {
	info
	success
	error
}

pub enum Theme {
	system
	light
	dark
}

pub struct AppState {
pub mut:
	current_view ViewMode
	theme        Theme
	language     string // code of a language, or '' for the system's
	notifies     bool = true // announce new messages
	// Mail
	folders             []domain.Folder
	selected_folder_id  string
	unread_only         bool     // the unread messages of the whole account, instead of the folder
	kept_unread         []string // read since, but still in the list
	selected_email_id   string
	emails              []domain.Email // texts cut down to a preview
	opened_email        ?domain.Email
	search              string       // words searched in all folders, or empty
	server_search       ServerSearch // the same search, on the server
	is_searching_server bool
	server_has_more     bool
	server_failure      string
	found_ids           []string // messages found by the server
	search_number       int
	plain_text          bool // prefer plain text, for the open message
	remote_images       bool // show its remote images
	reading_html        bool
	html_failed         string // message whose layout could not be read
	list_limit          int = emails_per_page // most messages shown
	more_local          bool   // the database holds more
	older_folder        string // folder whose older messages are wanted
	loading_older       string // folder being read
	unread              map[string]int
	draft               domain.Draft
	send_pending        bool
	is_busy             bool
	sync_pending        bool
	is_syncing          bool
	sync_error          string
	mark_pending        bool // some reads are to be reported to the server
	is_marking          bool
	mark_failed         bool // failure already announced
	synced_at           string
	arrivals            []domain.Email             // received, not announced yet
	downloads           []domain.AttachmentRequest // the first one is in progress if download_running
	download_running    bool
	moves               []domain.MoveRequest // messages hidden while waiting for the server
	moving              int                  // number of requests in progress, at the head of `moves`
	// Calendar
	month            time.Time = time.now()
	events           []domain.Event // around the month shown
	upcoming         []domain.Event
	calendars        []domain.Calendar
	viewed_event     ?domain.Event // event from a server, read-only
	calendar_pending bool
	calendar_syncing bool
	calendar_error   string
	online_edit      ?domain.OnlineEdit // change to make on a server
	online_edit_sent bool
	online_edits     int // finished changes, to rule out an outdated reading
	edits_at_reading int
	editing_event    bool
	event_form       domain.EventForm
	event_form_start domain.EventForm // state when opened, to detect unsaved input
	// Contacts
	contacts            []domain.Contact
	books               []domain.AddressBook // CardDAV address books
	known_addresses     map[string]bool      // addresses of the contacts, in lower case
	selected_contact_id string
	editing_contact     bool
	contact_form        domain.ContactForm
	contact_form_start  domain.ContactForm
	// Accounts
	accounts       []domain.Account
	adding_account bool
	account_form   domain.AccountForm
	sign_in        ?SignIn // sign-in through the browser
	sign_in_number int
	is_signing_in  bool
	// Guided tour: step shown, or -1
	tour_step        int = -1
	tour_has_account bool // the user already has an account
	// Brief message shown only once
	status_message string
	status_kind    NoticeKind
}

pub fn new_app_state() AppState {
	return AppState{}
}

pub fn (mut s AppState) set_view(mode ViewMode) {
	s.current_view = mode
}

pub fn (mut s AppState) set_status(msg string) {
	s.status_message = msg
	s.status_kind = .info
}

pub fn (mut s AppState) set_success(msg string) {
	s.status_message = msg
	s.status_kind = .success
}

pub fn (mut s AppState) set_error(msg string) {
	s.status_message = msg
	s.status_kind = .error
}

pub fn (s AppState) selected_folder() ?domain.Folder {
	for folder in s.folders {
		if folder.id == s.selected_folder_id {
			return folder
		}
	}
	return none
}

// calendar returns the online calendar of this event, or none if it is local.
pub fn (s AppState) calendar(event domain.Event) ?domain.Calendar {
	for calendar in s.calendars {
		if calendar.id == event.calendar_id {
			return calendar
		}
	}
	return none
}

pub fn (s AppState) selected_contact() ?domain.Contact {
	for contact in s.contacts {
		if contact.id == s.selected_contact_id {
			return contact
		}
	}
	return none
}

module app

import domain
import time

// Au-delà, « Charger plus » allonge la liste.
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
	notifies     bool = true // annoncer les nouveaux messages
	// Courrier
	folders             []domain.Folder
	selected_folder_id  string
	unread_only         bool     // les non lus de tout le compte, au lieu du dossier
	kept_unread         []string // lus depuis, mais encore dans la liste
	selected_email_id   string
	emails              []domain.Email // textes réduits à un aperçu
	opened_email        ?domain.Email
	search              string       // mots cherchés dans tous les dossiers, ou vide
	server_search       ServerSearch // la même recherche, sur le serveur
	is_searching_server bool
	server_has_more     bool
	server_failure      string
	found_ids           []string // messages trouvés par le serveur
	search_number       int
	plain_text          bool // préférer le texte seul, pour le message ouvert
	remote_images       bool // montrer ses images distantes
	reading_html        bool
	html_failed         string // message dont la mise en page n'a pas pu être lue
	list_limit          int = emails_per_page // messages affichés au plus
	more_local          bool   // la base en contient d'autres
	older_folder        string // dossier dont on veut des messages plus anciens
	loading_older       string // dossier dont la lecture est en cours
	unread              map[string]int
	draft               domain.Draft
	send_pending        bool
	is_busy             bool
	sync_pending        bool
	is_syncing          bool
	sync_error          string
	mark_pending        bool // des lectures sont à signaler au serveur
	is_marking          bool
	mark_failed         bool // échec déjà annoncé
	synced_at           string
	arrivals            []domain.Email             // reçus, pas encore annoncés
	downloads           []domain.AttachmentRequest // le premier est en cours si download_running
	download_running    bool
	moves               []domain.MoveRequest // messages masqués en attendant le serveur
	moving              int                  // nombre de demandes en cours, en tête de `moves`
	// Calendrier
	month            time.Time = time.now()
	events           []domain.Event // autour du mois affiché
	upcoming         []domain.Event
	calendars        []domain.Calendar
	viewed_event     ?domain.Event // événement d'un serveur, en lecture seule
	calendar_pending bool
	calendar_syncing bool
	calendar_error   string
	online_edit      ?domain.OnlineEdit // modification à faire sur un serveur
	online_edit_sent bool
	online_edits     int // modifications terminées, pour écarter une lecture dépassée
	edits_at_reading int
	editing_event    bool
	event_form       domain.EventForm
	event_form_start domain.EventForm // état à l'ouverture, pour repérer une saisie
	// Contacts
	contacts            []domain.Contact
	books               []domain.AddressBook // carnets CardDAV
	known_addresses     map[string]bool      // adresses des contacts, en minuscules
	selected_contact_id string
	editing_contact     bool
	contact_form        domain.ContactForm
	contact_form_start  domain.ContactForm
	// Comptes
	accounts       []domain.Account
	adding_account bool
	account_form   domain.AccountForm
	sign_in        ?SignIn // connexion par le navigateur
	sign_in_number int
	is_signing_in  bool
	// Visite guidée : étape affichée, ou -1
	tour_step        int = -1
	tour_has_account bool // l'utilisateur a déjà un compte
	// Message bref affiché une seule fois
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

// calendar renvoie l'agenda en ligne de cet événement, ou none s'il est local.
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

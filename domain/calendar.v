module domain

import time

pub enum EventStatus {
	tentative
	confirmed
	cancelled
}

pub enum AttendeeStatus {
	needs_action
	accepted
	declined
	tentative
}

// Calendar est un agenda lu sur un serveur.
pub struct Calendar {
pub mut:
	id         string
	account_id string
	name       string
	color      string // #rrvvbb, ou vide
	caldav_url string
	version    string // change dès que le serveur modifie l'agenda
	read_on    string // jour de la dernière lecture
	can_edit   bool   // Voodoo peut y écrire
	is_default bool   // reçoit les nouveaux événements
}

// CalendarUpdate est le nouveau contenu d'un agenda.
pub struct CalendarUpdate {
pub:
	calendar Calendar
	events   []Event
	skipped  []string // événements à la répétition non prise en charge
}

// CalendarSnapshot réunit les agendas d'un compte et ceux qui ont été relus.
pub struct CalendarSnapshot {
pub:
	account_id string
	source_url string // adresse et identifiant réellement utilisés
	username   string
	calendars  []Calendar
	updates    []CalendarUpdate
	contacts   ?[]Contact // none : pas lus, la copie locale est gardée
}

pub struct Attendee {
pub mut:
	name   string
	email  string
	status AttendeeStatus
}

pub struct Event {
pub mut:
	id          string
	calendar_id string
	uid         string
	title       string
	description string
	location    string
	start_time  time.Time
	end_time    time.Time
	is_all_day  bool
	is_meeting  bool // réunion avec d'autres personnes, en lecture seule
	status      EventStatus
	recurrence  string // vide : date unique
	href        string // fichier de l'événement sur un serveur CalDAV
	etag        string // change avec ce fichier
	attendees   []Attendee
	reminders   []int
	created_at  time.Time
	updated_at  time.Time
}

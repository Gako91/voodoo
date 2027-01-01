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

// Calendar is a calendar read from a server.
pub struct Calendar {
pub mut:
	id         string
	account_id string
	name       string
	color      string // #rrggbb, or empty
	caldav_url string
	version    string // changes whenever the server modifies the calendar
	read_on    string // day it was last read
	can_edit   bool   // Voodoo can write to it
	is_default bool   // receives new events
}

// CalendarUpdate is the new content of a calendar.
pub struct CalendarUpdate {
pub:
	calendar Calendar
	events   []Event
	skipped  []string // events whose recurrence is not supported
}

// CalendarSnapshot gathers an account's calendars and those that were read again.
pub struct CalendarSnapshot {
pub:
	account_id string
	source_url string // address and username actually used
	username   string
	calendars  []Calendar
	updates    []CalendarUpdate
	contacts   ?[]Contact // none: not read, the local copy is kept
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
	is_meeting  bool // meeting with other people, read-only
	status      EventStatus
	recurrence  string // empty: single date
	href        string // the event's file on a CalDAV server
	etag        string // changes with that file
	attendees   []Attendee
	reminders   []int
	created_at  time.Time
	updated_at  time.Time
}

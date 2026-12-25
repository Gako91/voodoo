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

pub struct Calendar {
pub mut:
	id          string
	account_id  string
	name        string
	color       string
	description string
	is_visible  bool
	caldav_url  string
	created_at  time.Time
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
	status      EventStatus
	recurrence  string
	attendees   []Attendee
	reminders   []int
	created_at  time.Time
	updated_at  time.Time
}

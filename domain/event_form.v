module domain

import i18n
import time

// EventForm holds what was typed for an event (dates YYYY-MM-DD, times HH:MM).
pub struct EventForm {
pub mut:
	id          string
	uid         string // identifies the creation, even when repeated
	calendar_id string
	title       string
	location    string
	description string
	start_date  string
	start_time  string = '09:00'
	end_date    string
	end_time    string = '10:00'
	is_all_day  bool
	// Date of an online series.
	is_recurring bool
}

pub fn new_event_form(e Event) EventForm {
	return EventForm{
		id:           e.id
		uid:          e.uid
		calendar_id:  e.calendar_id
		title:        e.title
		location:     e.location
		description:  e.description
		start_date:   e.start_time.ymmdd()
		start_time:   e.start_time.hhmm()
		end_date:     e.end_time.ymmdd()
		end_time:     e.end_time.hhmm()
		is_all_day:   e.is_all_day
		is_recurring: e.recurrence != ''
	}
}

// rebase applies to the current version `now` what the user changed since `start`,
// without undoing what changed elsewhere while they were typing.
pub fn (f EventForm) rebase(start EventForm, now EventForm) EventForm {
	is_moved := f.start_date != start.start_date || f.start_time != start.start_time
		|| f.end_date != start.end_date || f.end_time != start.end_time
		|| f.is_all_day != start.is_all_day
	dates := if is_moved { f } else { now }
	return EventForm{
		...dates
		title:       if f.title != start.title { f.title } else { now.title }
		location:    if f.location != start.location { f.location } else { now.location }
		description: if f.description != start.description {
			f.description
		} else {
			now.description
		}
	}
}

// apply updates the `base` event with the input.
pub fn (f EventForm) apply(base Event) !Event {
	if f.title.trim_space() == '' {
		return error(i18n.tr('Give the event a title'))
	}
	start_clock := if f.is_all_day { '00:00' } else { f.start_time }
	end_clock := if f.is_all_day { '23:59' } else { f.end_time }
	start := time.parse('${f.start_date} ${start_clock}:00') or {
		return error(i18n.tr('Invalid start date or time'))
	}
	end := time.parse('${f.end_date} ${end_clock}:00') or {
		return error(i18n.tr('Invalid end date or time'))
	}
	if end < start {
		return error(i18n.tr('The end must come after the start'))
	}
	return Event{
		...base
		title:       f.title.trim_space()
		location:    f.location.trim_space()
		description: f.description
		start_time:  start
		end_time:    end
		is_all_day:  f.is_all_day
		updated_at:  time.now()
	}
}

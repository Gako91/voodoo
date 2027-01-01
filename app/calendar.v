module app

import domain
import i18n
import rand
import storage
import time

fn (mut a App) shift_month(delta int) {
	index := a.state.month.year * 12 + a.state.month.month - 1 + delta
	a.state.month = time.new(year: index / 12, month: index % 12 + 1, day: 1)
}

fn (mut a App) show_today() {
	a.state.month = time.now()
}

// new_event opens an empty form for `date` (YYYY-MM-DD), or today.
fn (mut a App) new_event(date string) ! {
	a.state.check_online_edit()!
	if a.state.editing_event && a.state.event_form.id == '' && date != '' {
		// An event being created simply moves to another day.
		a.state.event_form.start_date = date
		a.state.event_form.end_date = date
		return
	}
	a.check_event_form()!
	day := if date == '' { time.now().ymmdd() } else { date }
	a.state.event_form = domain.EventForm{
		uid:         rand.uuid_v4()
		calendar_id: a.state.default_calendar()
		start_date:  day
		end_date:    day
	}
	a.state.event_form_start = a.state.event_form
	a.state.editing_event = true
	a.state.viewed_event = none
}

// check_event_form refuses to drop unsaved input without an explicit decision.
fn (a &App) check_event_form() ! {
	a.state.check_online_edit()!
	if a.state.editing_event && a.state.event_form != a.state.event_form_start {
		return error(i18n.tr('Save or cancel the current event first'))
	}
}

// open_event opens an event: editable if it is local, read-only otherwise.
fn (mut a App) open_event(id string) ! {
	a.check_event_form()!
	mut repo := storage.new_calendar_repository(&a.db)
	event := repo.get_event(id)!
	a.state.editing_event = a.state.can_edit(event)
	if !a.state.editing_event {
		a.state.viewed_event = event
		return
	}
	a.state.viewed_event = none
	a.state.event_form = domain.new_event_form(event)
	a.state.event_form_start = a.state.event_form
}

fn (mut a App) save_event() ! {
	mut form := a.state.event_form
	mut repo := storage.new_calendar_repository(&a.db)
	base := if form.id == '' {
		calendar_id := if form.calendar_id == '' { local_id } else { form.calendar_id }
		domain.Event{
			id:          if calendar_id == local_id { form.uid } else { '' }
			uid:         form.uid
			calendar_id: calendar_id
			status:      .confirmed
			created_at:  time.now()
		}
	} else {
		repo.get_event(form.id)!
	}
	if form.id != '' && base.calendar_id != local_id {
		form = form.rebase(a.state.event_form_start, domain.new_event_form(base))
	}
	event := form.apply(base)!
	if event.calendar_id != local_id {
		a.request_online_edit(
			account:      a.state.calendar_account(event.calendar_id)!
			action:       .save_event
			event_before: if form.id == '' { domain.Event{} } else { base }
			event:        event
		)!
		return
	}
	repo.save_event(event)!
	a.state.editing_event = false
	a.state.month = event.start_time
	a.state.set_success(i18n.tr('Event saved'))
}

fn (mut a App) delete_event() ! {
	mut repo := storage.new_calendar_repository(&a.db)
	event := repo.get_event(a.state.event_form.id)!
	if event.calendar_id != local_id {
		a.request_online_edit(
			account: a.state.calendar_account(event.calendar_id)!
			action:  .delete_event
			event:   event
		)!
		return
	}
	repo.delete_event(event.id)!
	a.state.editing_event = false
	a.state.set_success(i18n.tr('Event deleted'))
}

pub fn (s AppState) editable_calendars() []domain.Calendar {
	return s.calendars.filter(it.can_edit)
}

// default_calendar receives new events: the one the server designates, or the
// only online calendar.
fn (s AppState) default_calendar() string {
	calendars := s.editable_calendars()
	for calendar in calendars {
		if calendar.is_default {
			return calendar.id
		}
	}
	return if calendars.len == 1 { calendars[0].id } else { local_id }
}

fn (s AppState) can_edit(event domain.Event) bool {
	if event.calendar_id == local_id {
		return true
	}
	calendar := s.calendar(event) or { return false }
	return calendar.can_edit && !event.is_meeting
}

// calendar_account finds the account through which to write to this calendar.
fn (s AppState) calendar_account(calendar_id string) !domain.Account {
	for calendar in s.editable_calendars() {
		if calendar.id == calendar_id {
			return s.account(calendar.account_id) or { break }
		}
	}
	return error(i18n.tr('This calendar is no longer available'))
}

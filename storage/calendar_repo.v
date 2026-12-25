module storage

import domain
import time

pub struct CalendarRepository {
pub mut:
	db &Database
}

pub fn new_calendar_repository(db &Database) CalendarRepository {
	return CalendarRepository{
		db: db
	}
}

pub fn (mut r CalendarRepository) get_event(id string) !domain.Event {
	rows := r.db.db.exec_param('SELECT id, calendar_id, uid, title, description, location, start_time, end_time, is_all_day, status, recurrence, created_at, updated_at FROM events WHERE id = ?;', id)!
	if rows.len == 0 {
		return error('Événement non trouvé avec id: ${id}')
	}
	row := rows[0]
	return domain.Event{
		id:          row.vals[0]
		calendar_id: row.vals[1]
		uid:         row.vals[2]
		title:       row.vals[3]
		description: row.vals[4]
		location:    row.vals[5]
		start_time:  time.parse_iso8601(row.vals[6]) or { time.now() }
		end_time:    time.parse_iso8601(row.vals[7]) or { time.now() }
		is_all_day:  row.vals[8] == '1'
		status:      domain.EventStatus.from_string(row.vals[9]) or { domain.EventStatus.confirmed }
		recurrence:  row.vals[10]
		created_at:  time.parse_iso8601(row.vals[11]) or { time.now() }
		updated_at:  time.parse_iso8601(row.vals[12]) or { time.now() }
	}
}

pub fn (mut r CalendarRepository) list_events(calendar_id string) ![]domain.Event {
	mut events := []domain.Event{}
	rows := r.db.db.exec_param('SELECT id, calendar_id, uid, title, description, location, start_time, end_time, is_all_day, status, recurrence, created_at, updated_at FROM events WHERE calendar_id = ? ORDER BY start_time ASC;', calendar_id)!
	for row in rows {
		events << domain.Event{
			id:          row.vals[0]
			calendar_id: row.vals[1]
			uid:         row.vals[2]
			title:       row.vals[3]
			description: row.vals[4]
			location:    row.vals[5]
			start_time:  time.parse_iso8601(row.vals[6]) or { time.now() }
			end_time:    time.parse_iso8601(row.vals[7]) or { time.now() }
			is_all_day:  row.vals[8] == '1'
			status:      domain.EventStatus.from_string(row.vals[9]) or { domain.EventStatus.confirmed }
			recurrence:  row.vals[10]
			created_at:  time.parse_iso8601(row.vals[11]) or { time.now() }
			updated_at:  time.parse_iso8601(row.vals[12]) or { time.now() }
		}
	}
	return events
}

pub fn (mut r CalendarRepository) save_event(event domain.Event) ! {
	is_all_day := if event.is_all_day { 1 } else { 0 }
	start_str := event.start_time.format_ss()
	end_str := event.end_time.format_ss()
	created_str := event.created_at.format_ss()
	updated_str := event.updated_at.format_ss()

	r.db.db.exec_param_many('INSERT OR REPLACE INTO events (id, calendar_id, uid, title, description, location, start_time, end_time, is_all_day, status, recurrence, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);', [
		event.id,
		event.calendar_id,
		event.uid,
		event.title,
		event.description,
		event.location,
		start_str,
		end_str,
		is_all_day.str(),
		event.status.str(),
		event.recurrence,
		created_str,
		updated_str,
	])!
}

pub fn (mut r CalendarRepository) delete_event(id string) ! {
	r.db.db.exec_param('DELETE FROM events WHERE id = ?;', id)!
}

module storage

import db.sqlite
import domain
import time

const event_columns = 'id, calendar_id, uid, title, description, location, start_time, end_time, is_all_day, status, recurrence, created_at, updated_at, is_meeting, href, etag'
const calendar_columns = 'id, account_id, name, color, caldav_url, version, read_on, can_edit, is_default'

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
	rows := r.db.db.exec_param('SELECT ${event_columns} FROM events WHERE id = ?;', id)!
	if rows.len == 0 {
		return error('Événement introuvable')
	}
	return event_from_row(rows[0])
}

// list_events renvoie les événements qui touchent la période, tous agendas
// confondus.
pub fn (mut r CalendarRepository) list_events(from time.Time, to time.Time) ![]domain.Event {
	rows := r.db.db.exec_param_many('SELECT ${event_columns} FROM events WHERE start_time <= ? AND end_time >= ? ORDER BY start_time, title;', [
		to.format_ss(),
		from.format_ss(),
	])!
	return rows.map(event_from_row(it))
}

// upcoming renvoie les `limit` prochains événements, ceux en cours compris.
pub fn (mut r CalendarRepository) upcoming(from time.Time, limit int) ![]domain.Event {
	rows := r.db.db.exec_param('SELECT ${event_columns} FROM events WHERE end_time >= ? ORDER BY start_time, title LIMIT ${limit};',
		from.format_ss())!
	return rows.map(event_from_row(it))
}

fn event_from_row(row sqlite.Row) domain.Event {
	v := row.vals
	return domain.Event{
		id:          v[0]
		calendar_id: v[1]
		uid:         v[2]
		title:       v[3]
		description: v[4]
		location:    v[5]
		start_time:  time.parse_iso8601(v[6]) or { time.now() }
		end_time:    time.parse_iso8601(v[7]) or { time.now() }
		is_all_day:  v[8] == '1'
		status:      domain.EventStatus.from_string(v[9]) or { domain.EventStatus.confirmed }
		recurrence:  v[10]
		created_at:  time.parse_iso8601(v[11]) or { time.now() }
		updated_at:  time.parse_iso8601(v[12]) or { time.now() }
		is_meeting:  v[13] == '1'
		href:        v[14]
		etag:        v[15]
	}
}

pub fn (mut r CalendarRepository) list_calendars() ![]domain.Calendar {
	rows := r.db.db.exec('SELECT ${calendar_columns} FROM calendars ORDER BY name;')!
	return rows.map(domain.Calendar{
		id:         it.vals[0]
		account_id: it.vals[1]
		name:       it.vals[2]
		color:      it.vals[3]
		caldav_url: it.vals[4]
		version:    it.vals[5]
		read_on:    it.vals[6]
		can_edit:   it.vals[7] == '1'
		is_default: it.vals[8] == '1'
	})
}

// apply_snapshot enregistre une lecture des agendas d'un compte, en tout ou rien.
pub fn (mut r CalendarRepository) apply_snapshot(snapshot domain.CalendarSnapshot) ! {
	r.db.transaction('apply_calendars', fn [mut r, snapshot] () ! {
		for known in r.list_calendars()! {
			if known.account_id == snapshot.account_id && !snapshot.calendars.any(it.id == known.id) {
				r.delete_calendar(known.id)!
			}
		}
		for calendar in snapshot.calendars {
			// Un agenda peut changer de nom, de couleur ou de droits sans changer de contenu.
			r.db.db.exec_param_many('UPDATE calendars SET name = ?, color = ?, can_edit = ?, is_default = ? WHERE id = ?;', [
				calendar.name,
				calendar.color,
				flag(calendar.can_edit),
				flag(calendar.is_default),
				calendar.id,
			])!
		}
		for update in snapshot.updates {
			c := update.calendar
			r.delete_calendar(c.id)!
			r.db.db.exec_param_many('INSERT INTO calendars (${calendar_columns}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);', [
				c.id,
				c.account_id,
				c.name,
				c.color,
				c.caldav_url,
				c.version,
				c.read_on,
				flag(c.can_edit),
				flag(c.is_default),
			])!
			for event in update.events {
				r.save_event(event)!
			}
		}
	})!
}

fn (mut r CalendarRepository) delete_calendar(id string) ! {
	r.db.db.exec_param('DELETE FROM events WHERE calendar_id = ?;', id)!
	r.db.db.exec_param('DELETE FROM calendars WHERE id = ?;', id)!
}

// delete_account_calendars oublie la copie locale des agendas d'un compte.
pub fn (mut r CalendarRepository) delete_account_calendars(account_id string) ! {
	for calendar in r.list_calendars()! {
		if calendar.account_id == account_id {
			r.delete_calendar(calendar.id)!
		}
	}
}

// forget_version fait relire en entier un agenda modifié depuis Voodoo.
pub fn (mut r CalendarRepository) forget_version(calendar_id string) ! {
	r.db.db.exec_param("UPDATE calendars SET version = '' WHERE id = ?;", calendar_id)!
}

// keep_etag vaut pour toutes les dates d'un même fichier.
pub fn (mut r CalendarRepository) keep_etag(event domain.Event) ! {
	if event.href != '' {
		r.db.db.exec_param_many('UPDATE events SET etag = ? WHERE calendar_id = ? AND href = ?;', [
			event.etag,
			event.calendar_id,
			event.href,
		])!
	}
}

pub fn (mut r CalendarRepository) save_event(event domain.Event) ! {
	start_str := event.start_time.format_ss()
	end_str := event.end_time.format_ss()
	created_str := event.created_at.format_ss()
	updated_str := event.updated_at.format_ss()

	r.db.db.exec_param_many('INSERT OR REPLACE INTO events (${event_columns}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);', [
		event.id,
		event.calendar_id,
		event.uid,
		event.title,
		event.description,
		event.location,
		start_str,
		end_str,
		flag(event.is_all_day),
		event.status.str(),
		event.recurrence,
		created_str,
		updated_str,
		flag(event.is_meeting),
		event.href,
		event.etag,
	])!
}

pub fn (mut r CalendarRepository) delete_event(id string) ! {
	r.db.db.exec_param('DELETE FROM events WHERE id = ?;', id)!
}

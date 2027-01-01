module graph

import domain
import hash.fnv1a
import i18n
import json2
import net.http
import os
import time

const half_day = 12 * 3600
const event_fields = 'id,subject,body,location,start,end,isAllDay,isCancelled,isOrganizer,showAs,type,seriesMasterId,attendees'

struct RemoteCalendar {
	id         string
	name       string
	color      string @[json: hexColor]
	can_edit   bool   @[json: canEdit]
	is_default bool   @[json: isDefaultCalendar]
}

struct Moment {
	date_time string @[json: dateTime]
}

struct Body {
	content string
}

struct Location {
	name string @[json: displayName]
}

struct Attendee {
	kind string @[json: 'type']
}

struct RemoteEvent {
	id           string
	subject      string
	body         Body
	location     Location
	start        Moment
	end          Moment
	is_all_day   bool   @[json: isAllDay]
	is_cancelled bool   @[json: isCancelled]
	is_organizer bool   @[json: isOrganizer]
	show_as      string @[json: showAs]
	series       string @[json: seriesMasterId]
	attendees    []Attendee
}

pub fn (c Client) fetch_calendars(account_id string) ![]domain.Calendar {
	found := c.list[RemoteCalendar]('/calendars?$' +
		'select=id,name,hexColor,canEdit,isDefaultCalendar&$' + 'top=100')!
	return found.map(domain.Calendar{
		id:         '${account_id}|${it.id}'
		account_id: account_id
		name:       line(it.name)
		color:      clean_color(it.color)
		can_edit:   it.can_edit
		is_default: it.is_default
	})
}

// clean_color only keeps "#RRGGBB": the value ends up in the page.
fn clean_color(raw string) string {
	if raw.len != 7 || raw[0] != `#` || !raw[1..].bytes().all(it.is_hex_digit()) {
		return ''
	}
	return raw.to_lower()
}

// Unreadable: a shared calendar that Voodoo's permissions do not open.
pub struct Unreadable {
	Error
}

pub fn (e Unreadable) msg() string {
	return i18n.tr('shared calendar not readable')
}

// fetch_events reads every occurrence of the events in the period.
pub fn (c Client) fetch_events(calendar domain.Calendar, from time.Time, to time.Time) ![]domain.Event {
	path := '/calendars/${segment(calendar.id)}/calendarView?startDateTime=${from.ymmdd()}T00:00:00Z&endDateTime=${to.ymmdd()}T00:00:00Z&$' +
		'select=${event_fields}&$' + 'top=500'
	found := c.list[RemoteEvent](path) or {
		if err is HttpError && err.status in [403, 404] {
			return Unreadable{}
		}
		return err
	}
	mut events := []domain.Event{cap: found.len}
	for remote in found {
		if !remote.is_cancelled {
			events << remote.event(calendar.id)!
		}
	}
	return events
}

// version summarizes the content of a calendar, which Graph does not date.
pub fn version(events []domain.Event) string {
	return fnv1a.sum64_string(json2.encode(events)).hex()
}

fn (r RemoteEvent) event(calendar_id string) !domain.Event {
	start, end := if r.is_all_day {
		// The announced end is the next day; Voodoo keeps the last day.
		first, last := day_of(r.start)!, day_of(r.end)!.add_days(-1)
		first, (if last < first { first } else { last }).add(23 * time.hour + 59 * time.minute)
	} else {
		local_time(instant(r.start)!), local_time(instant(r.end)!)
	}
	return domain.Event{
		id:          '${calendar_id.all_before('|')}|${r.id}'
		calendar_id: calendar_id
		uid:         r.id
		title:       line(r.subject)
		description: text(r.body.content).trim_space()
		location:    line(r.location.name)
		start_time:  start
		end_time:    end
		is_all_day:  r.is_all_day
		status:      if r.show_as == 'tentative' {
			domain.EventStatus.tentative
		} else {
			domain.EventStatus.confirmed
		}
		recurrence:  if r.series == '' { '' } else { 'outlook' }
		// Editing or deleting a meeting would write to all its guests.
		is_meeting:  r.attendees.len > 0 || !r.is_organizer
	}
}

// instant reads a date in universal time, such as `2026-12-26T09:00:00.0000000`.
fn instant(m Moment) !i64 {
	raw := m.date_time
	if raw.len < 19 {
		return error(i18n.tr('date from Outlook not understood'))
	}
	t := time.parse(raw[..10] + ' ' + raw[11..19]) or {
		return error(i18n.tr('date from Outlook not understood'))
	}
	return written_seconds(t)
}

// written_seconds counts a date as written, whatever its time zone.
fn written_seconds(t time.Time) i64 {
	return i64(time.days_from_unix_epoch(t.year, t.month, t.day)) * 86400 + t.hour * 3600 +
		t.minute * 60 + t.second
}

// day_of rounds to the nearest midnight: depending on the calendar, an all-day
// event starts at midnight in universal time or in its own time zone.
fn day_of(m Moment) !time.Time {
	date := time.date_from_days_after_unix_epoch(int((instant(m)! + half_day) / 86400))
	return time.new(year: date.year, month: date.month, day: date.day)
}

// local_time gives the time shown by this computer, with no time zone attached.
fn local_time(seconds i64) time.Time {
	t := time.unix(seconds).local()
	return time.new(
		year:   t.year
		month:  t.month
		day:    t.day
		hour:   t.hour
		minute: t.minute
		second: t.second
	)
}

// save_event creates the event or sends only its changes.
pub fn (c Client) save_event(before domain.Event, event domain.Event) !domain.Event {
	is_new := before.id == ''
	for zone in all_day_zones(event) {
		fields := event_changes(before, event, zone)
		if fields.len == 0 {
			return event
		}
		method, path := if is_new {
			http.Method.post, '/calendars/${segment(event.calendar_id)}/events'
		} else {
			http.Method.patch, '/events/${segment(event.id)}'
		}
		body := c.request(method, c.base + path, json2.encode(fields)) or {
			// Outlook does not know every time zone name.
			if err is HttpError && err.status == 400 && zone != 'UTC' {
				continue
			}
			return err
		}
		remote := json2.decode[RemoteEvent](body) or {
			return error(i18n.tr('response from Outlook not understood'))
		}
		return remote.event(event.calendar_id)!
	}
	return error(i18n.tr('event refused by Outlook'))
}

pub fn (c Client) delete_event(event domain.Event) ! {
	c.remove('/events/${segment(event.id)}')!
}

// all_day_zones gives the time zones to try. An all-day event keeps the
// computer's: in universal time, it could spill over into the previous day.
fn all_day_zones(event domain.Event) []string {
	if !event.is_all_day {
		return ['UTC']
	}
	name := os.real_path('/etc/localtime').all_after('/zoneinfo/')
	return if name.starts_with('/') || name == 'UTC' { ['UTC'] } else { [name, 'UTC'] }
}

fn event_changes(before domain.Event, event domain.Event, zone string) map[string]json2.Any {
	is_new := before.id == ''
	mut fields := map[string]json2.Any{}
	if is_new {
		// A creation repeated after a lost connection does not make a duplicate.
		fields['transactionId'] = json2.Any(event.uid)
	}
	if is_new || event.title != before.title {
		fields['subject'] = json2.Any(event.title)
	}
	// The text may carry the link of an online meeting: untouched, it is never
	// sent back.
	if event.description.trim_space() != before.description.trim_space() {
		fields['body'] = json2.Any({
			'contentType': json2.Any('text')
			'content':     json2.Any(event.description)
		})
	}
	if event.location != before.location {
		fields['location'] = json2.Any({
			'displayName': json2.Any(event.location)
		})
	}
	if is_new || event.is_all_day != before.is_all_day
		|| event.start_time.format() != before.start_time.format()
		|| event.end_time.format() != before.end_time.format() {
		fields['isAllDay'] = json2.Any(event.is_all_day)
		if event.is_all_day {
			fields['start'] = moment('${event.start_time.ymmdd()}T00:00:00', zone)
			fields['end'] = moment('${event.end_time.add_days(1).ymmdd()}T00:00:00', zone)
		} else {
			fields['start'] = moment(universal(event.start_time), 'UTC')
			fields['end'] = moment(universal(event.end_time), 'UTC')
		}
	}
	return fields
}

fn moment(date string, zone string) json2.Any {
	return json2.Any({
		'dateTime': json2.Any(date)
		'timeZone': json2.Any(zone)
	})
}

// universal converts a time of this computer to universal time. time.Time only
// does so with today's offset, wrong after a daylight saving change.
fn universal(t time.Time) string {
	written := written_seconds(t)
	// Two passes are enough, even close to a daylight saving change.
	offset := local_offset(written - local_offset(written))
	return time.unix(written - offset).format_ss().replace(' ', 'T')
}

fn local_offset(instant i64) i64 {
	return written_seconds(time.unix(instant).local()) - instant
}

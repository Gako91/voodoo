module ical

import time
import domain

// Reading est le contenu d'un fichier iCalendar ; `skipped` nomme les événements
// dont la répétition n'a pas pu être calculée.
pub struct Reading {
pub mut:
	events  []domain.Event
	skipped []string
}

struct Occurrence {
	key   i64 // instant prévu par la règle, qui identifie l'occurrence
	start time.Time
	end   time.Time
}

// read_events renvoie chaque occurrence comprise entre `from` et `to`, à l'heure
// de cet ordinateur.
pub fn read_events(source string, from time.Time, to time.Time) Reading {
	mut reading := Reading{}
	for calendar in parse(source).children {
		if calendar.name != 'VCALENDAR' {
			continue
		}
		events := calendar.children.filter(it.name == 'VEVENT')
		// Une occurrence modifiée à part remplace celle que prévoit la règle.
		mut replaced := map[string]bool{}
		for event in events {
			if p := event.get('RECURRENCE-ID') {
				if key := property_key(p, calendar) {
					replaced['${event.text('UID')}#${key}'] = true
				}
			}
		}
		// Un seul invité suffit : le fichier est envoyé d'un bloc.
		meetings := events.filter(it.get('ATTENDEE') != none).map(it.text('UID'))
		for event in events {
			read_event(event, calendar, replaced, meetings, from, to, mut reading)
		}
	}
	return reading
}

fn read_event(event Component, calendar Component, replaced map[string]bool, meetings []string, from time.Time, to time.Time, mut reading Reading) {
	uid := event.text('UID')
	status := domain.EventStatus.from_string(event.text('STATUS').to_lower()) or {
		domain.EventStatus.confirmed
	}
	start_property := event.get('DTSTART') or { return }
	start := parse_moment(start_property.value) or { return }
	is_all_day := !start_property.value.contains('T')
	override := event.get('RECURRENCE-ID')
	mut starts := [start]
	if override == none {
		starts = all_starts(event, calendar, start, start_property, to) or {
			reading.skipped << event.text('SUMMARY')
			[start]
		}
	}
	zone := find_zone(start_property, calendar)
	length := event_length(event, calendar, start, start_property, is_all_day)
	for moment in starts {
		occurrence := locate(moment, zone, length, is_all_day)
		mut key := occurrence.key
		if p := override {
			key = property_key(p, calendar) or { key }
		} else if '${uid}#${key}' in replaced {
			continue
		}
		if status == .cancelled || occurrence.end < from || occurrence.start > to {
			continue
		}
		reading.events << domain.Event{
			id:          '${uid}#${key}'
			uid:         uid
			title:       event.text('SUMMARY')
			description: event.text('DESCRIPTION')
			location:    event.text('LOCATION')
			start_time:  occurrence.start
			end_time:    occurrence.end
			is_all_day:  is_all_day
			status:      status
			is_meeting:  uid in meetings
			recurrence:  repetition(event)
		}
	}
}

// repetition n'est vide que pour une date unique.
fn repetition(event Component) string {
	for name in ['RRULE', 'RDATE', 'RECURRENCE-ID'] {
		if p := event.get(name) {
			return p.value
		}
	}
	return ''
}

// all_starts applique la règle de répétition, les ajouts et les exceptions.
fn all_starts(event Component, calendar Component, start Moment, start_property Property, to time.Time) ![]Moment {
	zone := find_zone(start_property, calendar)
	last := time.days_from_unix_epoch(to.year, to.month, to.day) + 1
	mut starts := [start]
	if p := event.get('RRULE') {
		rule := parse_rule(p.value)!
		until := parse_moment(rule.until)
		is_instant := rule.until.ends_with('Z')
		has_clock := rule.until.contains('T')
		starts = rule.expand(start, last, fn [until, is_instant, has_clock, zone] (next Moment) bool {
			limit := until or { return false }
			if !has_clock {
				return next.days > limit.days
			}
			if is_instant {
				if z := zone {
					return z.instant(next) > limit.flat()
				}
			}
			return next.flat() > limit.flat()
		})
	}
	mut excluded := map[i64]bool{}
	for p in event.properties {
		if p.name !in ['EXDATE', 'RDATE'] {
			continue
		}
		for value in p.value.split(',') {
			// Une période `début/fin` ne compte que par son début.
			one := Property{
				...p
				value: value.all_before('/')
			}
			if p.name == 'EXDATE' {
				if key := property_key(one, calendar) {
					excluded[key] = true
				}
			} else if extra := parse_moment(one.value) {
				if starts.all(it.flat() != extra.flat()) {
					starts << extra
				}
			}
		}
	}
	return starts.filter(instant_in(zone, it) !in excluded)
}

fn instant_in(zone ?Zone, m Moment) i64 {
	return if z := zone { z.instant(m) } else { m.flat() }
}

fn property_key(p Property, calendar Component) ?i64 {
	m := parse_moment(p.value)?
	return instant_in(find_zone(p, calendar), m)
}

// event_length renvoie la durée en secondes.
fn event_length(event Component, calendar Component, start Moment, start_property Property, is_all_day bool) i64 {
	if p := event.get('DTEND') {
		if end := parse_moment(p.value) {
			length := instant_in(find_zone(p, calendar), end) - instant_in(find_zone(start_property,
				calendar), start)
			if length > 0 {
				return length
			}
		}
	} else if length := parse_duration(event.text('DURATION')) {
		return length
	}
	return if is_all_day { day_seconds } else { 0 }
}

fn locate(m Moment, zone ?Zone, length i64, is_all_day bool) Occurrence {
	if is_all_day {
		// La fin annoncée est le lendemain ; Voodoo garde le dernier jour.
		days := if length > day_seconds { int((length - 1) / day_seconds) } else { 0 }
		return Occurrence{
			key:   m.flat()
			start: m.time()
			end:   Moment{m.days + days, day_seconds - 60}.time()
		}
	}
	if z := zone {
		instant := z.instant(m)
		return Occurrence{
			key:   instant
			start: local_time(instant)
			end:   local_time(instant + length)
		}
	}
	return Occurrence{
		key:   m.flat()
		start: m.time()
		end:   moment_from_flat(m.flat() + length).time()
	}
}

// local_time donne l'heure affichée par cet ordinateur, sans fuseau attaché.
fn local_time(instant i64) time.Time {
	t := time.unix(instant).local()
	return time.new(
		year:   t.year
		month:  t.month
		day:    t.day
		hour:   t.hour
		minute: t.minute
		second: t.second
	)
}

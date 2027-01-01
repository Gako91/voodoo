module ical

import time

// Zone converts a written time into a real instant.
struct Zone {
	fixed    bool // UTC
	location ?&time.Location
	custom   ?Component // VTIMEZONE from the file, if the system does not know its name
}

// find_zone looks for the time zone of a date. Without one, the time is
// "floating": it applies as is, wherever you are.
fn find_zone(p Property, calendar Component) ?Zone {
	if p.value.trim_space().to_upper().ends_with('Z') {
		return Zone{
			fixed: true
		}
	}
	name := p.params['TZID'] or { return none }
	// Some programs prefix the name: /mozilla.org/20050126_1/Europe/Paris.
	parts := name.trim('/').split('/')
	for candidate in [name, parts#[-2..].join('/')] {
		if location := load_location(candidate) {
			return Zone{
				location: location
			}
		}
	}
	for c in calendar.children {
		if c.name == 'VTIMEZONE' && c.text('TZID') == name {
			return Zone{
				custom: c
			}
		}
	}
	return none
}

fn load_location(name string) ?&time.Location {
	// The name comes from the server and refers to a file.
	if name == '' || name.contains('..') || name.starts_with('/') {
		return none
	}
	return time.load_location(name) or { return none }
}

// instant returns the real instant, in seconds since 1970.
fn (z Zone) instant(m Moment) i64 {
	if z.fixed {
		return m.flat()
	}
	if custom := z.custom {
		return m.flat() - custom_offset(custom, m)
	}
	location := z.location or { return m.flat() }
	// Two passes are enough, even close to a clock change.
	mut offset := location.offset_at(m.flat()) or { 0 }
	offset = location.offset_at(m.flat() - offset) or { offset }
	return m.flat() - offset
}

// custom_offset applies the last clock change described by the file.
fn custom_offset(zone Component, m Moment) int {
	mut best := i64(min_i64)
	mut offset := 0
	for c in zone.children {
		start := parse_moment(c.text('DTSTART')) or { continue }
		mut onsets := [start]
		if raw := c.get('RRULE') {
			if rule := parse_rule(raw.value) {
				until := parse_moment(rule.until)
				onsets = rule.expand(recent_onset(rule, start, m), m.days, fn [until] (next Moment) bool {
					limit := until or { return false }
					return next.days > limit.days
				})
			}
		}
		for onset in onsets {
			// Before the very first change, the oldest one prevails.
			if (onset.flat() <= m.flat() && onset.flat() > best) || best == min_i64 {
				if onset.flat() <= m.flat() {
					best = onset.flat()
				}
				offset = parse_offset(c.text('TZOFFSETTO'))
			}
		}
	}
	return offset
}

// recent_onset avoids computing every year since 1601, the usual date of these
// rules.
fn recent_onset(rule Rule, start Moment, m Moment) Moment {
	year, month, _ := start.date()
	current, _, _ := m.date()
	if rule.frequency != .yearly || rule.interval != 1 || rule.count > 0 || current - year < 3 {
		return start
	}
	days := rule.month(current - 2, month, 1)
	return if days.len > 0 { Moment{days[0], start.seconds} } else { start }
}

// parse_offset reads an offset such as `+0530`, in seconds.
fn parse_offset(raw string) int {
	digits := raw.trim_left('+-')
	if digits.len < 4 {
		return 0
	}
	seconds := digits[..2].int() * 3600 + digits[2..4].int() * 60
	return if raw.starts_with('-') { -seconds } else { seconds }
}

module ical

import time

// Zone convertit une heure écrite en instant réel.
struct Zone {
	fixed    bool // UTC
	location ?&time.Location
	custom   ?Component // VTIMEZONE du fichier, si son nom est inconnu du système
}

// find_zone cherche le fuseau d'une date. Sans fuseau, l'heure est « flottante » :
// elle vaut telle quelle, où que l'on soit.
fn find_zone(p Property, calendar Component) ?Zone {
	if p.value.trim_space().to_upper().ends_with('Z') {
		return Zone{
			fixed: true
		}
	}
	name := p.params['TZID'] or { return none }
	// Certains logiciels préfixent le nom : /mozilla.org/20050126_1/Europe/Paris.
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
	// Le nom vient du serveur et désigne un fichier.
	if name == '' || name.contains('..') || name.starts_with('/') {
		return none
	}
	return time.load_location(name) or { return none }
}

// instant renvoie l'instant réel, en secondes depuis 1970.
fn (z Zone) instant(m Moment) i64 {
	if z.fixed {
		return m.flat()
	}
	if custom := z.custom {
		return m.flat() - custom_offset(custom, m)
	}
	location := z.location or { return m.flat() }
	// Deux passes suffisent, même près d'un changement d'heure.
	mut offset := location.offset_at(m.flat()) or { 0 }
	offset = location.offset_at(m.flat() - offset) or { offset }
	return m.flat() - offset
}

// custom_offset applique le dernier changement d'heure décrit par le fichier.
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
			// Avant le tout premier changement, le plus ancien fait foi.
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

// recent_onset évite de recalculer chaque année depuis 1601, date habituelle de
// ces règles.
fn recent_onset(rule Rule, start Moment, m Moment) Moment {
	year, month, _ := start.date()
	current, _, _ := m.date()
	if rule.frequency != .yearly || rule.interval != 1 || rule.count > 0 || current - year < 3 {
		return start
	}
	days := rule.month(current - 2, month, 1)
	return if days.len > 0 { Moment{days[0], start.seconds} } else { start }
}

// parse_offset lit un décalage comme `+0530`, en secondes.
fn parse_offset(raw string) int {
	digits := raw.trim_left('+-')
	if digits.len < 4 {
		return 0
	}
	seconds := digits[..2].int() * 3600 + digits[2..4].int() * 60
	return if raw.starts_with('-') { -seconds } else { seconds }
}

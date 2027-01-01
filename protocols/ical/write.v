module ical

import domain
import i18n
import time

// Files are edited line by line: reminders, time zones and fields specific to
// other programs are returned as is.

const zulu = Property{
	value: 'TZ'
}

struct File {
mut:
	lines []string // logical lines, folded as in the original
}

// Block is a VEVENT of the file, from `first` to `last` inclusive.
struct Block {
	first int
	last  int
	event Component
}

// new_file describes an event in a new file.
pub fn new_file(event domain.Event) string {
	mut block := ['BEGIN:VEVENT', 'UID:${escape(event.uid)}', 'END:VEVENT']
	block = patch(block, Component{}, domain.Event{}, event)
	mut lines := ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Voodoo//Voodoo//EN']
	lines << block
	lines << 'END:VCALENDAR'
	return File{lines}.text()
}

// edit_file applies to the file what differs between `before` and `event`. For a
// recurring event, only the date designated by the id changes.
pub fn edit_file(source string, before domain.Event, event domain.Event) !string {
	mut file := open_file(source)
	calendar := file.calendar()
	blocks := file.editable_events(event.uid)!
	key := date_key(event)
	target := find_date(blocks, calendar, key) or {
		master := find_master(blocks) or { return error(i18n.tr('this date no longer exists on the server')) }
		if !is_series(master.event) {
			file.replace(master, patch(file.lines[master.first..master.last + 1], calendar,
				before, event))
			return file.text()
		}
		single := single_date(file.lines[master.first..master.last + 1], master.event, calendar,
			key)!
		file.lines.insert(master.last + 1, patch(single, calendar, before, event))
		return file.text()
	}
	file.replace(target, patch(file.lines[target.first..target.last + 1], calendar, before, event))
	return file.text()
}

// remove_date removes the event, or a single date if it is recurring. The result
// is empty if nothing is left: the file must then be deleted.
pub fn remove_date(source string, event domain.Event) !string {
	mut file := open_file(source)
	calendar := file.calendar()
	key := date_key(event)
	mut blocks := file.editable_events(event.uid)!
	if target := find_date(blocks, calendar, key) {
		file.replace(target, [])
		blocks = file.editable_events(event.uid)!
	} else if master := find_master(blocks) {
		if !is_series(master.event) {
			return ''
		}
		// Refuses a date that is not in the series.
		series_date(master.event, calendar, key)!
	} else {
		return error(i18n.tr('this date no longer exists on the server'))
	}
	if master := find_master(blocks) {
		if moment := series_date(master.event, calendar, key) {
			mut block := file.lines[master.first..master.last + 1].clone()
			start := master.event.get('DTSTART') or { return error(i18n.tr('event without a date')) }
			block.insert(property_end(block), written('EXDATE', moment, start))
			file.replace(master, stamp(block))
		}
	}
	return if file.is_over(event.uid) { '' } else { file.text() }
}

fn open_file(source string) File {
	mut lines := []string{}
	// A photo spans thousands of folded lines, joined in one go.
	mut parts := []string{}
	for line in source.replace('\r\n', '\n').split('\n') {
		if line == '' {
			continue
		}
		if line[0] !in [` `, `\t`] && parts.len > 0 {
			lines << parts.join('\n')
			parts = []string{}
		}
		parts << line
	}
	if parts.len > 0 {
		lines << parts.join('\n')
	}
	return File{lines}
}

fn (f File) text() string {
	return f.lines.join('\n').replace('\n', '\r\n') + '\r\n'
}

fn (f File) calendar() Component {
	for c in parse(f.lines.join('\n')).children {
		if c.name == 'VCALENDAR' {
			return c
		}
	}
	return Component{}
}

fn (mut f File) replace(block Block, lines []string) {
	mut out := f.lines[..block.first].clone()
	out << lines
	out << f.lines[block.last + 1..]
	f.lines = out
}

fn (f File) events(uid string) []Block {
	mut blocks := []Block{}
	mut depth := 0
	mut first := -1
	for i, line in f.lines {
		name, value := boundary(line)
		if name == 'BEGIN' {
			depth++
			if depth == 2 && value == 'VEVENT' {
				first = i
			}
		} else if name == 'END' {
			if depth == 2 && first >= 0 {
				event := parse(f.lines[first..i + 1].join('\n')).children[0]
				if event.text('UID') == uid {
					blocks << Block{first, i, event}
				}
				first = -1
			}
			depth--
		}
	}
	return blocks
}

// editable_events refuses what Voodoo could not edit without damage.
fn (f File) editable_events(uid string) ![]Block {
	blocks := f.events(uid)
	for block in blocks {
		if block.event.get('ATTENDEE') != none {
			return error(i18n.tr('this event has attendees'))
		}
		if p := block.event.get('RECURRENCE-ID') {
			if 'RANGE' in p.params {
				return error(i18n.tr('this recurrence is not supported'))
			}
		}
	}
	return blocks
}

// is_over tells that no date is left. An endless recurrence always has some.
fn (f File) is_over(uid string) bool {
	for block in f.events(uid) {
		rule := block.event.get('RRULE') or { continue }
		parts := rule.value.to_upper()
		if !parts.contains('COUNT=') && !parts.contains('UNTIL=') {
			return false
		}
	}
	return read_events(f.text(), time.new(year: 1900, month: 1, day: 1), time.new(
		year:  2200
		month: 1
		day:   1
	)).events.all(it.uid != uid)
}

fn boundary(line string) (string, string) {
	p := parse_line(line) or { return '', '' }
	return if p.name in ['BEGIN', 'END'] { p.name } else { '' }, p.value.trim_space().to_upper()
}

// date_key is the end of the id given by read_events.
fn date_key(event domain.Event) i64 {
	return event.id.all_after_last('#').i64()
}

fn find_date(blocks []Block, calendar Component, key i64) ?Block {
	for block in blocks {
		p := block.event.get('RECURRENCE-ID') or { continue }
		if property_key(p, calendar) or { continue } == key {
			return block
		}
	}
	return none
}

fn find_master(blocks []Block) ?Block {
	for block in blocks {
		if block.event.get('RECURRENCE-ID') == none {
			return block
		}
	}
	return none
}

fn is_series(event Component) bool {
	return event.get('RRULE') != none || event.get('RDATE') != none
}

// series_date finds a date of the series, in the time of its own zone.
fn series_date(master Component, calendar Component, key i64) !Moment {
	p := master.get('DTSTART') or { return error(i18n.tr('event without a date')) }
	start := parse_moment(p.value) or { return error(i18n.tr('unreadable date')) }
	zone := find_zone(p, calendar)
	last := moment_from_flat(key + 2 * day_seconds).time()
	for moment in all_starts(master, calendar, start, p, last)! {
		if instant_in(zone, moment) == key {
			return moment
		}
	}
	return error(i18n.tr('this date no longer exists on the server'))
}

// single_date detaches a date from the series, without changing anything else.
fn single_date(master []string, event Component, calendar Component, key i64) ![]string {
	start := event.get('DTSTART') or { return error(i18n.tr('event without a date')) }
	first := parse_moment(start.value) or { return error(i18n.tr('unreadable date')) }
	date := series_date(event, calendar, key)!
	mut block := master.clone()
	for name in ['RRULE', 'RDATE', 'EXDATE', 'EXRULE'] {
		block = set(block, name, '')
	}
	is_all_day := !start.value.contains('T')
	length := event_length(event, calendar, first, start, is_all_day)
	mut end := ''
	if is_all_day {
		days := if length > day_seconds { int((length + day_seconds - 1) / day_seconds) } else { 1 }
		end = written('DTEND', Moment{date.days + days, 0}, start)
	} else if length > 0 {
		end = if zone := find_zone(start, calendar) {
			at_instant('DTEND', zone.instant(date) + length, start, zone)
		} else {
			written('DTEND', moment_from_flat(date.flat() + length), start)
		}
	}
	block = set(block, 'DURATION', '')
	block = set(block, 'DTSTART', written('DTSTART', date, start))
	block = set(block, 'DTEND', end)
	return set(block, 'RECURRENCE-ID', written('RECURRENCE-ID', date, start))
}

// patch rewrites only the modified fields of a VEVENT.
fn patch(original []string, calendar Component, before domain.Event, event domain.Event) []string {
	mut block := original.clone()
	if event.title != before.title {
		block = set(block, 'SUMMARY', text_line('SUMMARY', event.title))
	}
	if event.location != before.location {
		block = set(block, 'LOCATION', text_line('LOCATION', event.location))
		// These fields locate the old place.
		block = set(block, 'GEO', '')
		block = set(block, 'X-APPLE-STRUCTURED-LOCATION', '')
	}
	if event.description.trim_space() != before.description.trim_space() {
		block = set(block, 'DESCRIPTION', text_line('DESCRIPTION', event.description.trim_space()))
		block = set(block, 'X-ALT-DESC', '')
	}
	if event.is_all_day != before.is_all_day
		|| event.start_time.format() != before.start_time.format()
		|| event.end_time.format() != before.end_time.format() {
		like := parse(block.join('\n')).children[0].get('DTSTART') or { zulu }
		block = set(block, 'DURATION', '')
		if event.is_all_day {
			first, last := moment_of(event.start_time), moment_of(event.end_time)
			block = set(block, 'DTSTART', day_line('DTSTART', first.days))
			block = set(block, 'DTEND', day_line('DTEND', last.days + 1))
		} else {
			block = set(block, 'DTSTART', clock_line('DTSTART', event.start_time, like, calendar))
			// Without a duration, the standard forbids writing an end.
			block = set(block, 'DTEND', if event.end_time > event.start_time {
				clock_line('DTEND', event.end_time, like, calendar)
			} else {
				''
			})
		}
	}
	return stamp(block)
}

// stamp dates the change, for other programs.
fn stamp(original []string) []string {
	now := time.utc().custom_format('YYYYMMDD') + 'T' + time.utc().custom_format('HHmmss') + 'Z'
	sequence := parse(original.join('\n')).children[0].text('SEQUENCE').int()
	mut block := set(original, 'DTSTAMP', 'DTSTAMP:${now}')
	block = set(block, 'LAST-MODIFIED', 'LAST-MODIFIED:${now}')
	return set(block, 'SEQUENCE', 'SEQUENCE:${sequence + 1}')
}

// set replaces a field of the VEVENT, or removes it if `line` is empty. Fields of
// the same name in a reminder (VALARM) are not affected.
fn set(block []string, name string, line string) []string {
	mut out := []string{cap: block.len + 1}
	mut depth := 0
	mut done := line == ''
	for current in block {
		kind, _ := boundary(current)
		if kind == 'END' {
			depth--
		}
		if !done && ((kind == 'BEGIN' && depth == 1) || (kind == 'END' && depth == 0)) {
			out << line
			done = true
		}
		if kind == 'BEGIN' {
			depth++
		}
		if depth == 1 && kind == '' {
			p := parse_line(current) or { Property{} }
			if p.name == name {
				if !done {
					out << line
					done = true
				}
				continue
			}
		}
		out << current
	}
	return out
}

// property_end is the place of an added field: before the reminders.
fn property_end(block []string) int {
	for i in 1 .. block.len {
		kind, _ := boundary(block[i])
		if kind != '' {
			return i
		}
	}
	return block.len
}

// written writes a date in the same form and the same time zone as `like`.
fn written(name string, m Moment, like Property) string {
	if !like.value.contains('T') {
		return day_line(name, m.days)
	}
	clock := '${day_text(m.days)}T${m.seconds / 3600:02}${m.seconds % 3600 / 60:02}00'
	if like.value.trim_space().to_upper().ends_with('Z') {
		return '${name}:${clock}Z'
	}
	zone := like.params['TZID'] or { return '${name}:${clock}' }
	quoted := if zone.contains_any(':;,') { '"${zone}"' } else { zone }
	return fold('${name};TZID=${quoted}:${clock}')
}

fn day_line(name string, days int) string {
	return '${name};VALUE=DATE:${day_text(days)}'
}

fn day_text(days int) string {
	year, month, day := Moment{days, 0}.date()
	return '${year:04}${month:02}${day:02}'
}

// clock_line writes a time of this computer in the time zone of `like`.
fn clock_line(name string, t time.Time, like Property, calendar Component) string {
	if !like.value.contains('T') {
		return written(name, moment_from_flat(instant_here(t)), zulu)
	}
	zone := find_zone(like, calendar) or { return written(name, moment_of(t), like) }
	return at_instant(name, instant_here(t), like, zone)
}

fn at_instant(name string, instant i64, like Property, zone Zone) string {
	m := zone.wall(instant) or { return written(name, moment_from_flat(instant), zulu) }
	return written(name, m, like)
}

// wall gives the time as written in this zone. When winter time returns, one hour
// happens twice: none if the written time does not designate the right instant.
fn (z Zone) wall(instant i64) ?Moment {
	for shift in [0, -day_seconds, day_seconds] {
		near := moment_from_flat(instant + shift)
		m := moment_from_flat(instant + near.flat() - z.instant(near))
		if z.instant(m) == instant {
			return m
		}
	}
	return none
}

fn moment_of(t time.Time) Moment {
	return moment(t.year, t.month, t.day, t.hour * 3600 + t.minute * 60)
}

// instant_here converts a time shown by this computer.
fn instant_here(t time.Time) i64 {
	flat := moment_of(t).flat()
	// Two passes are enough, even close to a clock change.
	offset := offset_here(flat - offset_here(flat))
	return flat - offset
}

fn offset_here(instant i64) i64 {
	return moment_of(time.unix(instant).local()).flat() - instant
}

fn text_line(name string, value string) string {
	return if value == '' { '' } else { fold('${name}:${escape(value)}') }
}

fn escape(value string) string {
	mut out := []u8{cap: value.len}
	for c in value.replace('\r\n', '\n').bytes() {
		if c == `\n` {
			out << `\\`
			out << `n`
			continue
		}
		if c in [`\\`, `;`, `,`] {
			out << `\\`
		}
		if c >= 32 || c == `\t` {
			out << c
		}
	}
	return out.bytestr()
}

// fold cuts at 75 bytes, never in the middle of a character.
fn fold(line string) string {
	mut out := ''
	mut start := 0
	mut room := 75
	for line.len - start > room {
		mut end := start + room
		for end > start + 1 && line[end] & 0xc0 == 0x80 {
			end--
		}
		out += line[start..end] + '\n '
		start = end
		room = 74
	}
	return out + line[start..]
}

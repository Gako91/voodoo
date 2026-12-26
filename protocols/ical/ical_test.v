module ical

import os
import time

fn testsuite_begin() {
	// Les heures attendues sont celles de Paris, où que tourne le test.
	os.setenv('TZ', 'Europe/Paris', true)
}

fn calendar(body string) string {
	return 'BEGIN:VCALENDAR\r\n${body.replace('\n', '\r\n')}\r\nEND:VCALENDAR\r\n'
}

fn starts(body string) []string {
	from := time.new(year: 2026, month: 1, day: 1)
	to := time.new(year: 2027, month: 12, day: 31)
	return read_events(calendar(body), from, to).events.map(it.start_time.format())
}

fn event(lines string) string {
	return 'BEGIN:VEVENT\nUID:u\nSUMMARY:x\n${lines}\nEND:VEVENT'
}

fn test_text_and_folded_lines() {
	source := calendar('BEGIN:VEVENT\nUID:u\nSUMMARY:Réunion\\, sal\n le 2\nDESCRIPTION;ALTREP="http://a:b;c":un\\ndeux\\\\\nLOCATION:Lyon\nDTSTART:20261226T100000\nDURATION:PT1H30M\nEND:VEVENT')
	e := read_events(source, time.new(year: 2026, month: 1, day: 1), time.new(
		year:  2027
		month: 1
		day:   1
	)).events[0]
	assert e.title == 'Réunion, salle 2'
	assert e.description == 'un\ndeux\\'
	assert e.location == 'Lyon'
	assert e.start_time.format() == '2026-12-26 10:00', 'heure flottante'
	assert e.end_time.format() == '2026-12-26 11:30'
}

fn test_zones() {
	assert starts(event('DTSTART:20260701T100000Z')) == ['2026-07-01 12:00']
	assert starts(event('DTSTART;TZID=America/New_York:20260701T100000')) == ['2026-07-01 16:00']
	assert starts(event('DTSTART;TZID=/mozilla.org/2005/America/New_York:20260701T100000')) == [
		'2026-07-01 16:00',
	]
	// Nom propre à Windows : le fichier décrit lui-même le fuseau.
	windows := 'BEGIN:VTIMEZONE\nTZID:Tokyo Standard Time\nBEGIN:STANDARD\nDTSTART:16010101T000000\nTZOFFSETFROM:+0900\nTZOFFSETTO:+0900\nEND:STANDARD\nEND:VTIMEZONE\n'
	assert starts(windows + event('DTSTART;TZID=Tokyo Standard Time:20260701T100000')) == [
		'2026-07-01 03:00',
	]
	eastern := 'BEGIN:VTIMEZONE\nTZID:Est\nBEGIN:STANDARD\nDTSTART:16010101T020000\nRRULE:FREQ=YEARLY;BYDAY=1SU;BYMONTH=11\nTZOFFSETFROM:-0400\nTZOFFSETTO:-0500\nEND:STANDARD\nBEGIN:DAYLIGHT\nDTSTART:16010101T020000\nRRULE:FREQ=YEARLY;BYDAY=2SU;BYMONTH=3\nTZOFFSETFROM:-0500\nTZOFFSETTO:-0400\nEND:DAYLIGHT\nEND:VTIMEZONE\n'
	assert starts(eastern + event('DTSTART;TZID=Est:20260701T100000')) == ['2026-07-01 16:00']
	assert starts(eastern + event('DTSTART;TZID=Est:20261201T100000')) == ['2026-12-01 16:00']
}

fn test_recurrence_keeps_the_written_hour() {
	assert starts(event('DTSTART;TZID=Europe/Paris:20261019T090000\nRRULE:FREQ=WEEKLY;COUNT=3')) == [
		'2026-10-19 09:00',
		'2026-10-26 09:00',
		'2026-11-02 09:00',
	]
	assert starts(event('DTSTART:20261019T070000Z\nRRULE:FREQ=WEEKLY;UNTIL=20261026T070000Z')) == [
		'2026-10-19 09:00',
		'2026-10-26 08:00',
	]
}

fn test_exceptions_and_moved_occurrences() {
	body :=
		event('DTSTART;TZID=Europe/Paris:20261005T090000\nRRULE:FREQ=WEEKLY;COUNT=5\nEXDATE:20261012T070000Z\nRDATE;TZID=Europe/Paris:20261015T090000') +
			'\n' +
			event('RECURRENCE-ID;TZID=Europe/Paris:20261019T090000\nDTSTART;TZID=Europe/Paris:20261020T140000') +
			'\n' +
			event('RECURRENCE-ID;TZID=Europe/Paris:20261026T090000\nDTSTART;TZID=Europe/Paris:20261026T090000\nSTATUS:CANCELLED')
	mut found := starts(body)
	found.sort()
	assert found == ['2026-10-05 09:00', '2026-10-15 09:00', '2026-10-20 14:00', '2026-11-02 09:00']
}

fn test_all_day_events_end_on_their_last_day() {
	source := calendar(event('DTSTART;VALUE=DATE:20261224\nDTEND;VALUE=DATE:20261227'))
	e := read_events(source, time.new(year: 2026, month: 1, day: 1), time.new(
		year:  2027
		month: 1
		day:   1
	)).events[0]
	assert e.is_all_day
	assert e.start_time.format() == '2026-12-24 00:00'
	assert e.end_time.format() == '2026-12-26 23:59'
}

fn test_unknown_rules_are_reported() {
	reading := read_events(calendar(event('DTSTART:20261224T100000\nRRULE:FREQ=YEARLY;BYWEEKNO=20')),
		time.new(year: 2026, month: 1, day: 1), time.new(year: 2028, month: 1, day: 1))
	assert reading.skipped == ['x']
	assert reading.events.len == 1, 'la première date reste affichée'
}

fn test_broken_files_never_fail() {
	for source in ['', 'BEGIN:VCALENDAR', 'END:VEVENT', 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nDTSTART:2026',
		calendar(event('DTSTART:20261345T990000')),
		calendar(event('DTSTART:20261224T100000\nRRULE:FREQ=MONTHLY;BYMONTHDAY=31;BYMONTH=2')),
		calendar(event('DTSTART:20261224T100000\nRRULE:FREQ=')),
		calendar(event('DTSTART;TZID=../../etc/passwd:20261224T100000'))] {
		read_events(source, time.new(year: 2026, month: 1, day: 1), time.new(
			year:  2027
			month: 1
			day:   1
		))
	}
}

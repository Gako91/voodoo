module ical

import domain
import os
import time

fn testsuite_begin() {
	os.setenv('TZ', 'Europe/Paris', true)
	C.tzset()
}

fn C.tzset()

const series = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nX-UNKNOWN;A="b;c":café\r\nBEGIN:VEVENT\r\nUID:s@x\r\nSUMMARY:Class\r\nDTSTART;TZID=America/New_York:20260302T090000\r\nDURATION:PT1H30M\r\nRRULE:FREQ=WEEKLY;COUNT=5\r\nEXDATE;TZID=America/New_York:20260316T090000\r\nDESCRIPTION:A very long line folded by another program\\, with a few\r\n  áccénts\r\nBEGIN:VALARM\r\nACTION:DISPLAY\r\nDESCRIPTION:Reminder\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n'

fn read(source string) []domain.Event {
	return read_events(source, time.new(year: 2025, month: 1, day: 1), time.new(
		year:  2028
		month: 1
		day:   1
	)).events
}

fn single(fields string) string {
	return 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:u\nSUMMARY:One\n${fields}\nEND:VEVENT\nEND:VCALENDAR\n'
}

fn at(year int, month int, day int, hour int, minute int) time.Time {
	return time.new(year: year, month: month, day: day, hour: hour, minute: minute)
}

fn test_new_event_is_read_back() {
	for is_all_day in [false, true] {
		event := domain.Event{
			uid:         'new'
			title:       'Été, « thé » ; \\ ' + '🎉é'.repeat(40)
			location:    'Room 3'
			description: 'One line\n  then BEGIN:VEVENT\nend'
			start_time:  if is_all_day { at(2026, 7, 14, 0, 0) } else { at(2026, 7, 14, 9, 30) }
			end_time:    if is_all_day { at(2026, 7, 16, 23, 59) } else { at(2026, 7, 14, 11, 0) }
			is_all_day:  is_all_day
		}
		file := new_file(event)
		assert file.split('\r\n').all(it.len <= 75 && !it.contains('\n'))
		found := read(file)
		assert found.len == 1
		assert found[0].title == event.title && found[0].description == event.description
		assert found[0].location == event.location && found[0].is_all_day == is_all_day
		assert found[0].start_time == event.start_time && found[0].end_time == event.end_time
		if !is_all_day {
			assert file.contains('DTSTART:20260714T073000Z')
		}
	}
}

fn test_only_changed_fields_are_rewritten() {
	source := series.replace('RRULE:FREQ=WEEKLY;COUNT=5\r\n', '').replace('EXDATE;TZID=America/New_York:20260316T090000\r\n',
		'')
	before := read(source)[0]
	assert before.start_time == at(2026, 3, 2, 15, 0)
	renamed := edit_file(source, before, domain.Event{ ...before, title: 'Other' })!
	stamps := ['DTSTAMP', 'LAST-MODIFIED', 'SEQUENCE']
	kept := renamed.split('\r\n').filter(!stamps.contains(it.all_before(':')))
	assert kept == source.replace('SUMMARY:Class', 'SUMMARY:Other').split('\r\n')

	moved := edit_file(source, before, domain.Event{
		...before
		description: 'New'
		start_time:  at(2026, 3, 20, 15, 0)
		end_time:    at(2026, 3, 20, 16, 0)
	})!
	// On March 20, New York is already on summer time, Paris is not.
	assert moved.contains('DTSTART;TZID=America/New_York:20260320T100000\r\n')
	assert moved.contains('DTEND;TZID=America/New_York:20260320T110000\r\n')
	assert !moved.contains('DURATION')
	assert moved.contains('DESCRIPTION:New') && moved.contains('DESCRIPTION:Reminder'), 'the reminder is kept'
	assert read(moved)[0].start_time == at(2026, 3, 20, 15, 0)

	day := edit_file(source, before, domain.Event{
		...before
		is_all_day: true
		start_time: at(2026, 3, 20, 0, 0)
		end_time:   at(2026, 3, 21, 23, 59)
	})!
	assert day.contains('DTSTART;VALUE=DATE:20260320\r\n') && day.contains('DTEND;VALUE=DATE:20260322\r\n')
}

fn test_one_date_of_a_series() {
	dates := read(series)
	assert dates.map(it.start_time.ymmdd()) == ['2026-03-02', '2026-03-09', '2026-03-23', '2026-03-30']
	assert dates.all(it.recurrence != '')
	second := dates[1]
	changed := domain.Event{
		...second
		title:      'Moved'
		start_time: second.start_time.add_days(1)
		end_time:   second.end_time.add_days(1)
	}
	once := edit_file(series, second, changed)!
	assert once.contains('RECURRENCE-ID;TZID=America/New_York:20260309T090000\r\n')
	found := read(once)
	assert found.map('${it.start_time.ymmdd()} ${it.title}') == ['2026-03-02 Class', '2026-03-23 Class',
		'2026-03-30 Class', '2026-03-10 Moved']
	assert found[3].id == second.id && found[3].recurrence != ''
	assert found[3].end_time - found[3].start_time == 90 * time.minute

	// The same date, edited a second time and then deleted.
	twice := edit_file(once, found[3], domain.Event{ ...found[3], title: 'Again' })!
	assert twice.count('BEGIN:VEVENT') == 2
	assert read(twice).filter(it.title == 'Again').len == 1
	mut rest := remove_date(twice, found[3])!
	assert read(rest).map(it.start_time.ymmdd()) == ['2026-03-02', '2026-03-23', '2026-03-30']
	assert rest.contains('TRIGGER:-PT15M') && rest.contains('X-UNKNOWN;A="b;c":café')

	// Renaming a date without moving it leaves its time alone.
	renamed := read(edit_file(series, dates[3], domain.Event{ ...dates[3], title: 'End' })!)
	assert renamed.last().start_time == dates[3].start_time && renamed.last().end_time == dates[3].end_time

	if _ := remove_date(rest, second) {
		assert false, 'date already removed'
	}
	for date in [dates[0], dates[2]] {
		rest = remove_date(rest, date)!
		assert rest != ''
	}
	assert remove_date(rest, dates[3])! == '', 'no date left'
}

fn test_series_of_whole_days_and_endless_series() {
	source := single('DTSTART;VALUE=DATE:20260105\nDTEND;VALUE=DATE:20260107\nRRULE:FREQ=MONTHLY')
	dates := read(source)
	cut := remove_date(source, dates[1])!
	assert cut.contains('EXDATE;VALUE=DATE:20260205')
	assert read(cut).len == dates.len - 1
	edited := read(edit_file(source, dates[1], domain.Event{ ...dates[1], title: 'X' })!)
	x := edited.filter(it.title == 'X')[0]
	assert x.start_time == dates[1].start_time && x.end_time == dates[1].end_time && x.is_all_day
	assert edited.len == dates.len
}

fn test_simple_event_is_removed_with_its_file() {
	source := single('DTSTART:20260105T100000Z\nDTEND:20260105T110000Z')
	assert remove_date(source, read(source)[0])! == ''
}

fn test_what_would_do_harm_is_refused() {
	meeting := single('DTSTART:20260105T100000Z\nATTENDEE:mailto:zoe@x.fr')
	unknown := single('DTSTART:20260105T100000Z\nRRULE:FREQ=HOURLY')
	for source in [meeting, unknown] {
		event := read(source)[0]
		assert event.is_meeting == (source == meeting)
		if _ := edit_file(source, event, domain.Event{ ...event, title: 'X' }) {
			assert false, source
		}
		if _ := remove_date(source, event) {
			assert false, source
		}
	}
}

fn test_the_hour_that_happens_twice() {
	// October 25, 2026, 0:30 and 1:30 UTC: 2:30 in Paris, twice.
	for clock in ['003000', '013000'] {
		source := single('DTSTART;TZID=Europe/Paris:20261024T120000')
		instant := time.new(year: 2026, month: 10, day: 25, hour: clock[..2].int(), minute: 30)
		zone := find_zone(parse(source).children[0].children[0].get('DTSTART')?, Component{})?
		line := at_instant('DTSTART', moment_of(instant).flat(), Property{
			value:  '20261024T120000'
			params: {
				'TZID': 'Europe/Paris'
			}
		}, zone)
		p := parse_line(line)?
		assert property_key(p, Component{})? == moment_of(instant).flat(), line
	}
}

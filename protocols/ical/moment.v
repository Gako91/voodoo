module ical

import time

const day_seconds = 24 * 3600

// Moment est une date et une heure telles qu'écrites, sans fuseau. Les
// répétitions se calculent ainsi : « 9 h » reste 9 h après un changement d'heure.
struct Moment {
	days    int // depuis le 1er janvier 1970
	seconds int // depuis minuit
}

fn moment(year int, month int, day int, seconds int) Moment {
	return Moment{
		days:    time.days_from_unix_epoch(year, month, day)
		seconds: seconds
	}
}

fn (m Moment) date() (int, int, int) {
	t := time.date_from_days_after_unix_epoch(m.days)
	return t.year, t.month, t.day
}

// weekday vaut 0 le lundi.
fn (m Moment) weekday() int {
	return ((m.days + 3) % 7 + 7) % 7
}

fn (m Moment) flat() i64 {
	return i64(m.days) * day_seconds + m.seconds
}

fn moment_from_flat(value i64) Moment {
	mut days := value / day_seconds
	mut seconds := value % day_seconds
	if seconds < 0 {
		seconds += day_seconds
		days--
	}
	return Moment{int(days), int(seconds)}
}

fn (m Moment) time() time.Time {
	year, month, day := m.date()
	return time.new(
		year:   year
		month:  month
		day:    day
		hour:   m.seconds / 3600
		minute: m.seconds % 3600 / 60
		second: m.seconds % 60
	)
}

// parse_moment lit `AAAAMMJJ` ou `AAAAMMJJTHHMMSS`, avec un Z facultatif.
fn parse_moment(raw string) ?Moment {
	text := raw.trim_space().trim_right('Zz')
	date := text.all_before('T')
	if date.len != 8 || !date.bytes().all(it.is_digit()) {
		return none
	}
	year, month, day := date[..4].int(), date[4..6].int(), date[6..].int()
	if month < 1 || month > 12 || day < 1 || day > month_length(year, month) {
		return none
	}
	mut seconds := 0
	if text.contains('T') {
		clock := text.all_after('T')
		if clock.len < 4 || !clock.bytes().all(it.is_digit()) {
			return none
		}
		hour, minute := clock[..2].int(), clock[2..4].int()
		if hour > 23 || minute > 59 {
			return none
		}
		seconds = hour * 3600 + minute * 60
	}
	return moment(year, month, day, seconds)
}

fn month_length(year int, month int) int {
	return time.days_in_month(month, year) or { 31 }
}

// parse_duration lit une durée comme `P1DT2H30M`, en secondes.
fn parse_duration(raw string) ?int {
	text := raw.trim_space().trim_left('+')
	if !text.starts_with('P') {
		return none
	}
	mut total := 0
	mut number := 0
	for c in text[1..] {
		match c {
			`0`...`9` { number = number * 10 + int(c - `0`) }
			`T` {}
			else {
				total += number * match c {
					`W` { 7 * day_seconds }
					`D` { day_seconds }
					`H` { 3600 }
					`M` { 60 }
					`S` { 1 }
					else { return none }
				}
				number = 0
			}
		}
	}
	return total
}

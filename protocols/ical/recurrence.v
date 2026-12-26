module ical

// Une règle sans fin ni résultat s'arrête quand même.
const max_periods = 40_000

enum Frequency {
	daily
	weekly
	monthly
	yearly
}

struct WeekDay {
	day     int // 0 le lundi
	ordinal int // 2 : le deuxième, -1 : le dernier, 0 : tous
}

struct Rule {
mut:
	frequency  Frequency
	interval   int = 1
	count      int
	until      string
	months     []int
	month_days []int
	week_days  []WeekDay
	positions  []int
	week_start int
}

const day_names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']

// parse_rule lit une règle RRULE, et refuse ce qu'elle ne saurait pas calculer :
// mieux vaut le dire qu'afficher de mauvaises dates.
fn parse_rule(raw string) !Rule {
	mut rule := Rule{}
	mut has_frequency := false
	for part in raw.trim_space().to_upper().split(';') {
		value := part.all_after('=')
		numbers := value.split(',').map(it.int())
		match part.all_before('=') {
			'FREQ' {
				rule.frequency = Frequency.from_string(value.to_lower()) or {
					return error('répétition ${value} non prise en charge')
				}
				has_frequency = true
			}
			'INTERVAL' {
				rule.interval = if numbers[0] > 0 { numbers[0] } else { 1 }
			}
			'COUNT' {
				rule.count = numbers[0]
			}
			'UNTIL' {
				rule.until = value
			}
			'BYMONTH' {
				rule.months = numbers
			}
			'BYMONTHDAY' {
				rule.month_days = numbers
			}
			'BYSETPOS' {
				rule.positions = numbers
			}
			'WKST' {
				rule.week_start = parse_week_day(value)!.day
			}
			'BYDAY' {
				for name in value.split(',') {
					rule.week_days << parse_week_day(name)!
				}
			}
			'' {}
			else {
				return error('répétition ${part} non prise en charge')
			}
		}
	}
	if !has_frequency {
		return error('répétition illisible')
	}
	return rule
}

fn parse_week_day(raw string) !WeekDay {
	name := raw.trim_space()
	if name.len < 2 {
		return error('jour illisible')
	}
	day := day_names.index(name[name.len - 2..])
	if day < 0 {
		return error('jour illisible')
	}
	return WeekDay{day, name[..name.len - 2].trim_left('+').int()}
}

// expand renvoie les débuts successifs, `start` compris, jusqu'au jour `last`.
// `after_until` dit si un début dépasse la fin de la règle.
fn (r Rule) expand(start Moment, last int, after_until fn (Moment) bool) []Moment {
	mut out := [start]
	for period in 0 .. max_periods {
		first, mut days := r.period_days(start, period * r.interval)
		if first > last {
			break
		}
		days.sort()
		if r.positions.len > 0 {
			mut chosen := []int{}
			for position in r.positions {
				index := if position > 0 { position - 1 } else { days.len + position }
				if index >= 0 && index < days.len && days[index] !in chosen {
					chosen << days[index]
				}
			}
			chosen.sort()
			days = chosen.clone()
		}
		for day in days {
			if day <= start.days {
				continue
			}
			next := Moment{day, start.seconds}
			if day > last || (r.count > 0 && out.len >= r.count) || after_until(next) {
				return out
			}
			out << next
		}
	}
	return out
}

// period_days renvoie le premier jour de la période et les jours retenus.
fn (r Rule) period_days(start Moment, offset int) (int, []int) {
	year, month, day := start.date()
	match r.frequency {
		.daily {
			candidate := Moment{start.days + offset, 0}
			_, m, d := candidate.date()
			keep := r.allows_month(m) && r.allows_month_day(candidate, d)
				&& (r.week_days.len == 0 || r.week_days.any(it.day == candidate.weekday()))
			return candidate.days, if keep { [candidate.days] } else { []int{} }
		}
		.weekly {
			monday := start.days - (start.weekday() - r.week_start + 7) % 7 + 7 * offset
			mut days := []int{}
			wanted := if r.week_days.len > 0 {
				r.week_days.map(it.day)
			} else {
				[
					start.weekday(),
				]
			}
			for i in 0 .. 7 {
				candidate := Moment{monday + i, 0}
				_, m, _ := candidate.date()
				if candidate.weekday() in wanted && r.allows_month(m) {
					days << candidate.days
				}
			}
			return monday, days
		}
		.monthly {
			index := year * 12 + month - 1 + offset
			first := moment(index / 12, index % 12 + 1, 1, 0).days
			return first, if r.allows_month(index % 12 + 1) {
				r.month(index / 12, index % 12 + 1, day)
			} else {
				[]int{}
			}
		}
		.yearly {
			current := year + offset
			first := moment(current, 1, 1, 0).days
			if r.week_days.len > 0 && r.months.len == 0 {
				// Sans mois, « le 2e mardi » se compte dans l'année.
				length := moment(current + 1, 1, 1, 0).days - first
				return first, matching_days(first, length, r.week_days).filter(fn [r] (value int) bool {
					candidate := Moment{value, 0}
					_, _, d := candidate.date()
					return r.allows_month_day(candidate, d)
				})
			}
			months := if r.months.len > 0 {
				r.months
			} else if r.month_days.len > 0 {
				[]int{len: 12, init: index + 1}
			} else {
				[month]
			}
			mut days := []int{}
			for m in months {
				if m >= 1 && m <= 12 {
					days << r.month(current, m, day)
				}
			}
			return first, days
		}
	}
}

fn (r Rule) allows_month(month int) bool {
	return r.months.len == 0 || month in r.months
}

fn (r Rule) allows_month_day(m Moment, day int) bool {
	if r.month_days.len == 0 {
		return true
	}
	year, month, _ := m.date()
	return day in r.month_days || day - month_length(year, month) - 1 in r.month_days
}

// month renvoie les jours retenus d'un mois ; un 31 absent est sauté.
fn (r Rule) month(year int, month int, default_day int) []int {
	first := moment(year, month, 1, 0).days
	length := month_length(year, month)
	if r.week_days.len > 0 {
		return matching_days(first, length, r.week_days).filter(r.allows_month_day(Moment{it, 0},
			it - first + 1))
	}
	mut days := []int{}
	for wanted in if r.month_days.len > 0 { r.month_days } else { [default_day] } {
		day := if wanted < 0 { length + wanted + 1 } else { wanted }
		if day >= 1 && day <= length && first + day - 1 !in days {
			days << first + day - 1
		}
	}
	return days
}

// matching_days cherche des jours de semaine, comme « le 2e mardi », parmi
// `length` jours.
fn matching_days(first int, length int, wanted []WeekDay) []int {
	mut days := []int{}
	for w in wanted {
		mut all := []int{}
		for i in 0 .. length {
			if Moment{first + i, 0}.weekday() == w.day {
				all << first + i
			}
		}
		if w.ordinal != 0 {
			index := if w.ordinal > 0 { w.ordinal - 1 } else { all.len + w.ordinal }
			all = if index >= 0 && index < all.len { [all[index]] } else { []int{} }
		}
		for day in all {
			if day !in days {
				days << day
			}
		}
	}
	return days
}

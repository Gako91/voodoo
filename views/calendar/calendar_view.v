module calendar

import app
import domain
import time
import views.markup

const max_events_per_day = 3

fn spans(event domain.Event, day time.Time) bool {
	key := day.ymmdd()
	return event.start_time.ymmdd() <= key && key <= event.end_time.ymmdd()
}

// render_calendar_view affiche le mois, à côté de l'agenda ou du formulaire.
pub fn render_calendar_view(state app.AppState) string {
	month := state.month
	mut out := '<section class="page"><header class="bar"><h1>${markup.months[month.month - 1].capitalize()} ${month.year}</h1>'
	out += '<button class="btn" id="cal_today" data-event="cal_today">Aujourd\'hui</button>'
	out += '<button class="btn square" id="cal_prev" data-event="cal_prev" aria-label="Mois précédent" title="Mois précédent">${markup.icon('left')}</button>'
	out += '<button class="btn square" id="cal_next" data-event="cal_next" aria-label="Mois suivant" title="Mois suivant">${markup.icon('right')}</button>'
	out += '<span class="spacer"></span><button class="btn primary" data-event="btn_add_event">${markup.icon('plus')}<span>Événement</span></button></header><div class="split"><div class="month">'
	out += '<div class="weekdays" aria-hidden="true">'
	for name in ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'] {
		out += '<span>${name}</span>'
	}
	out += '</div><div class="days">'

	first := time.new(year: month.year, month: month.month, day: 1)
	today := time.now().ymmdd()
	offset := first.day_of_week() - 1
	length := time.days_in_month(month.month, month.year) or { 31 }
	cells := (offset + length + 6) / 7 * 7
	for i in 0 .. cells {
		day := first.add_days(i - offset)
		key := day.ymmdd()
		mut class := 'day'
		if day.month != month.month {
			class += ' other'
		}
		if key == today {
			class += ' today'
		}
		out += '<div class="${class}" data-event="day_${key}"><button class="number" data-event="day_${key}" aria-label="Ajouter un événement le ${markup.long_date(day)}">${day.day}</button>'
		events := state.events.filter(spans(it, day))
		// Sans cela, « +1 » prendrait la place de l'événement qu'il cache.
		shown := if events.len > max_events_per_day { max_events_per_day - 1 } else { events.len }
		for event in events[..shown] {
			label := if event.is_all_day || event.start_time.ymmdd() != key {
				event.title
			} else {
				'${event.start_time.hhmm()} ${event.title}'
			}
			out += '<button class="chip" data-event="event_${markup.esc(event.id)}" title="${markup.esc(label)}">${markup.esc(label)}</button>'
		}
		if events.len > shown {
			names := events[shown..].map(it.title).join(', ')
			out += '<span class="more" title="${markup.esc(names)}">+${events.len - shown} autres</span>'
		}
		out += '</div>'
	}
	out += '</div></div><aside class="side">'
	out += if state.editing_event {
		render_event_editor(state.event_form)
	} else {
		render_agenda(state.events)
	}
	return out + '</aside></div></section>'
}

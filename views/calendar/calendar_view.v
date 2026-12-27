module calendar

import app
import domain
import time
import views.markup

const max_events_per_day = 3

fn spans(event domain.Event, day time.Time) bool {
	key := day.ymmdd()
	// Une soirée finie à minuit n'occupe pas le lendemain.
	end := if event.end_time > event.start_time {
		event.end_time.add(-time.second)
	} else {
		event.end_time
	}
	return event.start_time.ymmdd() <= key && key <= end.ymmdd()
}

// color_style donne à un événement la couleur de son agenda, déjà vérifiée.
fn color_style(state app.AppState, event domain.Event) string {
	calendar := state.calendar(event) or { return '' }
	return if calendar.color == '' { '' } else { ' style="--mark:${markup.esc(calendar.color)}"' }
}

// render_calendar_view affiche le mois, à côté de l'agenda ou du formulaire.
pub fn render_calendar_view(state app.AppState) string {
	month := state.month
	mut out := '<section class="page"><header class="bar"><h1>${markup.months[month.month - 1].capitalize()} ${month.year}</h1>'
	out += '<button class="btn" id="cal_today" data-event="cal_today">Aujourd\'hui</button>'
	out += '<button class="btn square" id="cal_prev" data-event="cal_prev" aria-label="Mois précédent" title="Mois précédent">${markup.icon('left')}</button>'
	out += '<button class="btn square" id="cal_next" data-event="cal_next" aria-label="Mois suivant" title="Mois suivant">${markup.icon('right')}</button>'
	out += '<span class="spacer"></span>'
	if state.reads_calendars() {
		busy := if state.calendar_syncing || state.calendar_pending { ' busy' } else { '' }
		out += '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="Actualiser" title="Actualiser (F5)">${markup.icon('refresh')}</button>'
	}
	out += '<button class="btn primary" data-event="btn_add_event">${markup.icon('plus')}<span>Événement</span></button></header>'
	if state.reads_calendars() && state.calendar_error != '' && !state.calendar_syncing {
		out += '<p class="alert" role="status">Actualisation incomplète. ${markup.esc(state.calendar_error)}</p>'
	}
	out += '<div class="split"><div class="month">'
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
			out += '<button class="chip"${color_style(state, event)} data-event="event_${markup.esc(event.id)}" title="${markup.esc(label)}">${markup.esc(label)}</button>'
		}
		if events.len > shown {
			names := events[shown..].map(it.title).join(', ')
			out += '<span class="more" title="${markup.esc(names)}">+${events.len - shown} autres</span>'
		}
		out += '</div>'
	}
	out += '</div></div>'
	if event := state.viewed_event {
		return out + render_event(state, event) + '</div></section>'
	}
	out += '<aside class="side">'
	out += if state.editing_event {
		render_event_editor(state)
	} else {
		render_agenda(state)
	}
	return out + '</aside></div></section>'
}

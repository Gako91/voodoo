module calendar

import domain
import time
import views.markup

const max_agenda_events = 20

// render_agenda liste les prochains événements.
pub fn render_agenda(events []domain.Event) string {
	today := time.now().ymmdd()
	upcoming := events.filter(it.end_time.ymmdd() >= today)
	mut out := '<header><h2>À venir</h2></header>'
	if upcoming.len == 0 {
		return out + markup.empty_state('calendar', 'Rien de prévu', 'Cliquez sur un jour pour ajouter un événement.')
	}
	out += '<div class="items" id="agenda" data-scroll>'
	for i, event in upcoming {
		if i == max_agenda_events {
			break
		}
		when := if event.is_all_day {
			'Toute la journée'
		} else {
			'${event.start_time.hhmm()} – ${event.end_time.hhmm()}'
		}
		out += '<button class="item" data-event="event_${markup.esc(event.id)}"><span class="muted">${markup.long_date(event.start_time).capitalize()}</span>'
		out += '<strong>${markup.esc(event.title)}</strong><span class="muted">${when}</span>'
		if event.location != '' {
			out += '<span class="muted place">${markup.icon('place')}${markup.esc(event.location)}</span>'
		}
		out += '</button>'
	}
	return out + '</div>'
}

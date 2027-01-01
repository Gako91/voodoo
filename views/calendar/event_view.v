module calendar

import app
import domain
import i18n
import views.markup

// render_agenda lists the upcoming events.
pub fn render_agenda(state app.AppState) string {
	upcoming := state.upcoming
	mut out := '<header><h2>${i18n.tr('Upcoming')}</h2></header>'
	if upcoming.len == 0 {
		return out + markup.empty_state('calendar', i18n.tr('Nothing planned'), i18n.tr('Click a day to add an event.'))
	}
	out += '<div class="items" id="agenda" data-scroll>'
	for event in upcoming {
		out += '<button class="item" data-event="event_${markup.esc(event.id)}"><span class="muted">${markup.long_date(event.start_time).capitalize()}</span>'
		out += '<strong>${markup.esc(event.title)}</strong><span class="muted">${hours(event)}</span>'
		if event.location != '' {
			out += '<span class="muted place">${markup.icon('place')}${markup.esc(event.location)}</span>'
		}
		out += '</button>'
	}
	return out + '</div>'
}

fn hours(event domain.Event) string {
	return if event.is_all_day {
		i18n.tr('All day')
	} else {
		'${event.start_time.hhmm()} – ${event.end_time.hhmm()}'
	}
}

fn detail(label string, value string) string {
	return if value == '' {
		''
	} else {
		'<div><dt>${label}</dt><dd>${markup.esc(value)}</dd></div>'
	}
}

// render_event shows an online event, which Voodoo does not edit.
fn render_event(state app.AppState, event domain.Event) string {
	reason := if event.is_meeting {
		i18n.tr('Meeting with guests, read-only')
	} else {
		i18n.tr('Read-only')
	}
	mut out := '<article class="side card" id="event_card" data-scroll><header class="identity"><div><h1>${markup.esc(event.title)}</h1><p class="muted">${reason}</p></div><span class="spacer"></span>'
	out += '<button class="btn quiet square" data-event="btn_close_event" data-cancel aria-label="${i18n.tr('Close the event')}" title="${i18n.tr('Close (Esc)')}">${markup.icon('close')}</button></header><dl>'
	start, end := markup.long_date(event.start_time), markup.long_date(event.end_time)
	out += detail(i18n.tr('Date'), if start == end {
		start.capitalize()
	} else {
		i18n.tr('From {0} to {1}', start, end)
	})
	out += detail(i18n.tr('Time'), hours(event)) + detail(i18n.tr('Location'), event.location)
	if calendar := state.calendar(event) {
		out += detail(i18n.tr('In calendar'), calendar.name)
	}
	if event.recurrence != '' {
		out += detail(i18n.tr('Repeats'), i18n.tr('Recurring event'))
	}
	return out + detail(i18n.tr('Notes'), event.description) + '</dl></article>'
}

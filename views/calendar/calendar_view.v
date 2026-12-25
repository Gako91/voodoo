module calendar

import domain
import views.markup

pub struct CalendarView {}

pub fn render_calendar_view(events []domain.Event) string {
	mut out := '<section class="pane"><header><h1>📅  CALENDRIER &amp; ÉVÉNEMENTS</h1>'
	out += '<button class="btn success" data-event="btn_add_event">+ Nouvel événement</button></header>'

	default_events := [
		domain.Event{ id: '1', title: "Réunion d'équipe Voodoo", location: 'Salle V', description: "Revue d'avancement de l'interface Vulpi." },
		domain.Event{ id: '2', title: 'Session de synchronisation IMAP', location: 'En ligne', description: 'Tests de charge et validation des protocoles.' },
	]

	event_list := if events.len > 0 { events } else { default_events }

	for event in event_list {
		out += '<article class="card"><h2>${markup.esc(event.title)}</h2>'
		out += '<p class="meta">Lieu : ${markup.esc(event.location)}  —  ${markup.esc(event.description)}</p></article>'
	}
	return out + '</section>'
}

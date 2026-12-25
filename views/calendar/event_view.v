module calendar

import domain
import views.markup

pub struct EventDetailView {}

pub fn render_event_view(event domain.Event) string {
	mut out := '<section class="pane"><header><h1>${markup.esc(event.title)}</h1></header>'
	out += '<p class="meta">Lieu : ${markup.esc(event.location)}</p>'
	out += '<p class="body">${markup.esc(event.description)}</p>'
	return out + '</section>'
}

module contacts

import domain
import views.markup

pub struct ContactDetailView {}

pub fn render_contact_view(contact domain.Contact) string {
	mut out := '<section class="pane"><header><h1>${markup.esc(contact.full_name())}</h1></header>'
	out += '<p class="meta">Société : ${markup.esc(contact.organization)}</p>'
	out += '<p class="meta">Poste : ${markup.esc(contact.job_title)}</p>'
	return out + '</section>'
}

module contacts

import domain
import views.markup

pub struct ContactListView {}

pub fn render_contact_list(contacts []domain.Contact) string {
	mut out := '<section class="pane"><header><h1>📇  CARNET D\'ADRESSES</h1>'
	out += '<button class="btn success" data-event="btn_add_contact">+ Nouveau contact</button></header>'

	default_contacts := [
		domain.Contact{ id: '1', first_name: 'Jean', last_name: 'Dupont', organization: 'Voodoo Tech', job_title: 'Architecte Logiciel' },
		domain.Contact{ id: '2', first_name: 'Marie', last_name: 'Curie', organization: 'Laboratoire V', job_title: 'Chercheuse' },
	]

	contact_list := if contacts.len > 0 { contacts } else { default_contacts }

	for contact in contact_list {
		out += '<article class="card"><h2>${markup.esc(contact.full_name())}</h2>'
		out += '<p class="meta">${markup.esc(contact.job_title)} chez ${markup.esc(contact.organization)}</p></article>'
	}
	return out + '</section>'
}

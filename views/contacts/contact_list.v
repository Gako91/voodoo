module contacts

import app
import views.markup

pub fn render_contact_list(state app.AppState) string {
	mut out := '<section class="list" aria-label="Contacts"><header><h1>Contacts</h1><button class="btn square" data-event="btn_add_contact" aria-label="Nouveau contact" title="Nouveau contact">${markup.icon('plus')}</button></header>'
	if state.contacts.len == 0 {
		return out + markup.empty_state('contacts', 'Aucun contact', 'Le bouton + crée votre première fiche.') +
			'</section>'
	}
	out += markup.filter('contact_filter', 'contact_items', 'Filtrer les contacts')
	out += '<div class="items" id="contact_items" data-scroll>'
	for contact in state.contacts {
		id := markup.esc(contact.id)
		name := contact.full_name()
		current := if contact.id == state.selected_contact_id { ' aria-current="true"' } else { '' }
		detail := if contact.organization != '' && contact.organization != name {
			contact.organization
		} else if contact.emails.len > 0 {
			contact.emails[0].address
		} else {
			''
		}
		out += '<button class="item with-avatar" id="contact_${id}" data-event="contact_${id}"${current}>${markup.avatar(name)}'
		out += '<span><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(detail)}</span></span></button>'
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p></div></section>'
}

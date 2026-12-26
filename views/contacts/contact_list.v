module contacts

import app
import views.markup

// render_contacts affiche le répertoire ; la fiche s'ouvre à côté.
pub fn render_contacts(state app.AppState) string {
	return '<section class="page"><header class="bar"><h1>Contacts</h1><span class="spacer"></span>' +
		(if state.contacts.len > 0 {
			markup.filter('contact_filter', 'contact_items', 'Filtrer')
		} else {
			''
		}) +
		render_refresh(state) +
		'<button class="btn primary" data-event="btn_add_contact">${markup.icon('plus')}<span>Contact</span></button></header>' +
		render_alert(state) +
		'<div class="split">${render_contact_list(state)}${render_contact_pane(state)}</div></section>'
}

fn render_refresh(state app.AppState) string {
	if state.graph_accounts().len == 0 {
		return ''
	}
	busy := if state.calendar_syncing || state.calendar_pending { ' busy' } else { '' }
	return '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="Actualiser" title="Actualiser (F5)">${markup.icon('refresh')}</button>'
}

fn render_alert(state app.AppState) string {
	if state.graph_accounts().len == 0 || state.calendar_error == '' || state.calendar_syncing {
		return ''
	}
	return '<p class="alert" role="status">Actualisation incomplète. ${markup.esc(state.calendar_error)}</p>'
}

fn render_contact_list(state app.AppState) string {
	if state.contacts.len == 0 {
		return '<div class="blank">' +
			markup.empty_state('contacts', 'Aucun contact', 'Le bouton Contact crée votre première fiche.') +
			'</div>'
	}
	mut out := '<div class="list items" id="contact_items" aria-label="Contacts" data-scroll>'
	for contact in state.contacts {
		id := markup.esc(contact.id)
		name := contact.full_name()
		current := if contact.id == state.selected_contact_id { ' aria-current="true"' } else { '' }
		company := if contact.organization == name { '' } else { contact.organization }
		email := if contact.emails.len > 0 { contact.emails[0].address } else { '' }
		phone := if contact.phone_numbers.len > 0 { contact.phone_numbers[0].number } else { '' }
		out += '<button class="item contact-item" id="contact_${id}" data-event="contact_${id}"${current}>${markup.avatar(name)}<strong>${markup.esc(name)}</strong>'
		out += '<span class="cell">${markup.esc(company)}</span><span class="cell">${markup.esc(email)}</span><span class="cell phone">${markup.esc(phone)}</span></button>'
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p></div>'
}

module contacts

import app
import i18n
import views.markup

// render_contacts shows the address book; the contact opens beside it.
pub fn render_contacts(state app.AppState) string {
	return '<section class="page"><header class="bar"><h1>${i18n.tr('Contacts')}</h1><span class="spacer"></span>' +
		(if state.contacts.len > 0 {
			markup.filter('contact_filter', 'contact_items', i18n.tr('Filter'))
		} else {
			''
		}) +
		render_refresh(state) +
		'<button class="btn primary" data-event="btn_add_contact">${markup.icon('plus')}<span>${i18n.tr('Contact')}</span></button></header>' +
		render_alert(state) +
		'<div class="split">${render_contact_list(state)}${render_contact_pane(state)}</div></section>'
}

fn render_refresh(state app.AppState) string {
	if !state.reads_contacts() {
		return ''
	}
	busy := if state.calendar_syncing || state.calendar_pending { ' busy' } else { '' }
	return '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="${i18n.tr('Refresh')}" title="${i18n.tr('Refresh (F5)')}">${markup.icon('refresh')}</button>'
}

fn render_alert(state app.AppState) string {
	if !state.reads_contacts() || state.calendar_error == '' || state.calendar_syncing {
		return ''
	}
	return '<p class="alert" role="status">${i18n.tr('Incomplete refresh.')} ${markup.esc(state.calendar_error)}</p>'
}

fn render_contact_list(state app.AppState) string {
	if state.contacts.len == 0 {
		return '<div class="blank">' +
			markup.empty_state('contacts', i18n.tr('No contacts'), i18n.tr('The Contact button creates your first contact.')) +
			'</div>'
	}
	mut out := '<div class="list items" id="contact_items" aria-label="${i18n.tr('Contacts')}" data-scroll>'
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
	return out + '<p class="no-match" hidden>${i18n.tr('No results')}</p></div>'
}

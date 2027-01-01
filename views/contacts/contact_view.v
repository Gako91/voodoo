module contacts

import app
import domain
import i18n
import views.markup

// render_contact_pane shows the chosen contact or its form.
pub fn render_contact_pane(state app.AppState) string {
	if state.editing_contact {
		return render_contact_editor(state)
	}
	contact := state.selected_contact() or { return '' }
	return render_contact_view(state, contact)
}

fn row(label string, value string) string {
	return if value == '' {
		''
	} else {
		'<div><dt>${markup.esc(label)}</dt><dd>${markup.esc(value)}</dd></div>'
	}
}

pub fn render_contact_view(state app.AppState, contact domain.Contact) string {
	name := contact.full_name()
	role := [contact.job_title, contact.organization].filter(it != '' && it != name).join(' · ')
	mut out := '<article class="side card" id="card_${markup.esc(contact.id)}" data-scroll><header class="identity">${markup.avatar(name)}<div><h1>${markup.esc(name)}</h1><p class="muted">${markup.esc(role)}</p></div></header>'
	if state.is_saving_online() {
		return out + '<p role="status">${i18n.tr('Deleting {0}…', state.online_place())}</p></article>'
	}
	out += '<div class="tools">'
	if contact.emails.len > 0 {
		out += '<button class="btn primary" data-event="btn_write_contact">${markup.icon('mail')}<span>${i18n.tr('Write')}</span></button>'
	}
	if state.can_edit_contact(contact) {
		out += '<button class="btn" data-event="btn_edit_contact">${markup.icon('edit')}<span>${i18n.tr('Edit')}</span></button>'
		out += '<button class="btn quiet danger" data-event="btn_delete_contact" data-confirm="${i18n.tr('Delete this contact?')}">${i18n.tr('Delete')}</button>'
	}
	out += '</div><dl>'
	for email in contact.emails {
		out += row(if email.label == '' {
			i18n.tr('Email')
		} else {
			domain.shown_label(email.label)
		}, email.address)
	}
	for phone in contact.phone_numbers {
		out += row(if phone.label == '' {
			i18n.tr('Phone')
		} else {
			domain.shown_label(phone.label)
		}, phone.number)
	}
	for a in contact.addresses {
		lines := [a.street, '${a.postal_code} ${a.city}'.trim_space(), a.state, a.country]
		out += row(if a.label == '' { i18n.tr('Address') } else { domain.shown_label(a.label) }, lines.filter(it != '').join('\n'))
	}
	if account := state.account(contact.account_id) {
		mut book := 'Outlook'
		for b in state.books {
			if b.id == contact.book_id {
				book = b.name
			}
		}
		out += row(i18n.tr('Address book'), '${book} (${account.email_address})')
	}
	return out + row(i18n.tr('Notes'), contact.notes) + '</dl></article>'
}

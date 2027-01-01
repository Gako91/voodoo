module contacts

import app
import domain
import i18n
import views.markup

fn labelled_row(name string, index int, label string, value string, tag string) string {
	return '<div class="pair">' +
		markup.field(name: '${name}_${index}', label: label, value: value) +
		markup.field(
			name:        '${name}_label_${index}'
			label:       i18n.tr('Label')
			value:       domain.shown_label(tag)
			placeholder: i18n.tr('Work, mobile…')
		) +
		'</div>'
}

// phone_row offers the only categories that Outlook knows.
fn phone_row(index int, phone domain.PhoneNumber) string {
	mut out := '<div class="pair">' + markup.field(
		name:  'contact_phone_${index}'
		label: i18n.tr('Phone')
		value: phone.number
	)
	out += '<div class="field"><label for="contact_phone_label_${index}">${i18n.tr('Type')}</label><select id="contact_phone_label_${index}" name="contact_phone_label_${index}">'
	for label in [domain.phone_mobile, domain.phone_work, domain.phone_home] {
		selected := if label == phone.label { ' selected' } else { '' }
		out += '<option value="${label}"${selected}>${domain.shown_label(label)}</option>'
	}
	return out + '</select></div></div>'
}

// render_contacts_choice offers the address book of a new contact.
fn render_contacts_choice(state app.AppState) string {
	accounts := state.graph_accounts()
	books := state.editable_books()
	if state.contact_form.id != '' || (accounts.len == 0 && books.len == 0) {
		return ''
	}
	mut out := '<div class="segments" role="group" aria-label="${i18n.tr('Address book')}">'
	for account in accounts {
		id := markup.esc(account.id)
		out += '<button id="contacts_in_${id}" data-event="contacts_in_${id}" aria-pressed="${account.id == state.contact_form.account_id}">Outlook (${markup.esc(account.email_address)})</button>'
	}
	for book in books {
		id := markup.esc(book.id)
		mut owner := ''
		if account := state.account(book.account_id) {
			owner = ' (${account.email_address})'
		}
		out += '<button id="contacts_in_${id}" data-event="contacts_in_${id}" aria-pressed="${book.id == state.contact_form.book_id}">${markup.esc(book.name + owner)}</button>'
	}
	return out +
		'<button id="contacts_in_${app.local_id}" data-event="contacts_in_${app.local_id}" aria-pressed="${state.contact_form.account_id == app.local_id}">${i18n.tr('On this computer')}</button></div>'
}

pub fn render_contact_editor(state app.AppState) string {
	form := state.contact_form
	is_outlook := state.graph_accounts().any(it.id == form.account_id)
	frozen := if state.is_saving_online() { ' inert' } else { '' }
	title := if form.id == '' { i18n.tr('New contact') } else { i18n.tr('Edit the contact') }
	mut out := '<section class="side wide form" id="contact_editor" data-scroll${frozen}><header><h1>${title}</h1></header>' + render_contacts_choice(state)
	out += '<div class="pair">' +
		markup.field(
			name:      'contact_first_name'
			label:     i18n.tr('First name')
			value:     form.first_name
			autofocus: true
		)
	out += markup.field(
		name:  'contact_last_name'
		label: i18n.tr('Last name')
		value: form.last_name
	) + '</div>'
	out += '<div class="pair">' +
		markup.field(
			name:  'contact_organization'
			label: i18n.tr('Company')
			value: form.organization
		)
	out += markup.field(
		name:  'contact_job_title'
		label: i18n.tr('Job title')
		value: form.job_title
	) +
		'</div>'
	for i, email in form.emails {
		out += if is_outlook {
			markup.field(name: 'contact_email_${i}', label: i18n.tr('Email'), value: email.address)
		} else {
			labelled_row('contact_email', i, i18n.tr('Email'), email.address, email.label)
		}
	}
	out += '<button class="btn quiet small" data-event="btn_more_emails">${markup.icon('plus')}<span>${i18n.tr('Add an address')}</span></button>'
	for i, phone in form.phones {
		out += if is_outlook {
			phone_row(i, phone)
		} else {
			labelled_row('contact_phone', i, i18n.tr('Phone'), phone.number, phone.label)
		}
	}
	out += '<button class="btn quiet small" data-event="btn_more_phones">${markup.icon('plus')}<span>${i18n.tr('Add a number')}</span></button>'
	out += markup.textarea('contact_notes', i18n.tr('Notes'), form.notes)
	if state.is_saving_online() {
		return out + '<footer><span role="status">${i18n.tr('Saving {0}…', state.online_place())}</span></footer></section>'
	}
	out += '<footer><button class="btn primary" data-event="btn_save_contact" data-submit>${i18n.tr('Save')}</button>'
	return out +
		'<button class="btn quiet" data-event="btn_cancel_contact" data-cancel>${i18n.tr('Cancel')}</button></footer></section>'
}

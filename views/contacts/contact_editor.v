module contacts

import app
import domain
import views.markup

fn labelled_row(name string, index int, label string, value string, tag string) string {
	return '<div class="pair">' +
		markup.field(name: '${name}_${index}', label: label, value: value) +
		markup.field(
			name:        '${name}_label_${index}'
			label:       'Libellé'
			value:       tag
			placeholder: 'Travail, mobile…'
		) +
		'</div>'
}

// phone_row propose les seules catégories qu'Outlook connaisse.
fn phone_row(index int, phone domain.PhoneNumber) string {
	mut out := '<div class="pair">' + markup.field(
		name:  'contact_phone_${index}'
		label: 'Téléphone'
		value: phone.number
	)
	out += '<div class="field"><label for="contact_phone_label_${index}">Type</label><select id="contact_phone_label_${index}" name="contact_phone_label_${index}">'
	for label in [domain.phone_mobile, domain.phone_work, domain.phone_home] {
		selected := if label == phone.label { ' selected' } else { '' }
		out += '<option${selected}>${label}</option>'
	}
	return out + '</select></div></div>'
}

// render_contacts_choice propose le carnet d'une nouvelle fiche.
fn render_contacts_choice(state app.AppState) string {
	accounts := state.graph_accounts()
	books := state.editable_books()
	if state.contact_form.id != '' || (accounts.len == 0 && books.len == 0) {
		return ''
	}
	mut out := '<div class="segments" role="group" aria-label="Carnet">'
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
		'<button id="contacts_in_${app.local_id}" data-event="contacts_in_${app.local_id}" aria-pressed="${state.contact_form.account_id == app.local_id}">Sur cet ordinateur</button></div>'
}

pub fn render_contact_editor(state app.AppState) string {
	form := state.contact_form
	is_outlook := state.graph_accounts().any(it.id == form.account_id)
	frozen := if state.is_saving_online() { ' inert' } else { '' }
	title := if form.id == '' { 'Nouveau contact' } else { 'Modifier le contact' }
	mut out := '<section class="side wide form" id="contact_editor" data-scroll${frozen}><header><h1>${title}</h1></header>' + render_contacts_choice(state)
	out += '<div class="pair">' +
		markup.field(
			name:      'contact_first_name'
			label:     'Prénom'
			value:     form.first_name
			autofocus: true
		)
	out += markup.field(name: 'contact_last_name', label: 'Nom', value: form.last_name) + '</div>'
	out += '<div class="pair">' +
		markup.field(name: 'contact_organization', label: 'Société', value: form.organization)
	out += markup.field(name: 'contact_job_title', label: 'Fonction', value: form.job_title) +
		'</div>'
	for i, email in form.emails {
		out += if is_outlook {
			markup.field(name: 'contact_email_${i}', label: 'E-mail', value: email.address)
		} else {
			labelled_row('contact_email', i, 'E-mail', email.address, email.label)
		}
	}
	out += '<button class="btn quiet small" data-event="btn_more_emails">${markup.icon('plus')}<span>Ajouter une adresse</span></button>'
	for i, phone in form.phones {
		out += if is_outlook {
			phone_row(i, phone)
		} else {
			labelled_row('contact_phone', i, 'Téléphone', phone.number, phone.label)
		}
	}
	out += '<button class="btn quiet small" data-event="btn_more_phones">${markup.icon('plus')}<span>Ajouter un numéro</span></button>'
	out += markup.textarea('contact_notes', 'Notes', form.notes)
	if state.is_saving_online() {
		return out + '<footer><span role="status">Enregistrement ${state.online_place()}…</span></footer></section>'
	}
	out += '<footer><button class="btn primary" data-event="btn_save_contact" data-submit>Enregistrer</button>'
	return out +
		'<button class="btn quiet" data-event="btn_cancel_contact" data-cancel>Annuler</button></footer></section>'
}

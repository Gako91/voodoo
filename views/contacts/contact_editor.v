module contacts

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

pub fn render_contact_editor(form domain.ContactForm) string {
	title := if form.id == '' { 'Nouveau contact' } else { 'Modifier le contact' }
	mut out := '<section class="side wide form" id="contact_editor" data-scroll><header><h1>${title}</h1></header>'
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
		out += labelled_row('contact_email', i, 'E-mail', email.address, email.label)
	}
	out += '<button class="btn quiet small" data-event="btn_more_emails">${markup.icon('plus')}<span>Ajouter une adresse</span></button>'
	for i, phone in form.phones {
		out += labelled_row('contact_phone', i, 'Téléphone', phone.number, phone.label)
	}
	out += '<button class="btn quiet small" data-event="btn_more_phones">${markup.icon('plus')}<span>Ajouter un numéro</span></button>'
	out += markup.textarea('contact_notes', 'Notes', form.notes)
	out += '<footer><button class="btn primary" data-event="btn_save_contact" data-submit>Enregistrer</button>'
	return out +
		'<button class="btn quiet" data-event="btn_cancel_contact" data-cancel>Annuler</button></footer></section>'
}

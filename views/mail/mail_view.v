module mail

import app
import domain
import views.markup

pub fn render_mail_view(state app.AppState) string {
	email := state.opened_email or {
		if state.emails.len == 0 {
			return '<section class="detail"></section>'
		}
		return '<section class="detail">' +
			markup.empty_state('mail', 'Choisissez un message', 'Les flèches ↑ et ↓ parcourent la liste.') +
			'</section>'
	}
	name := sender_name(email)
	mut out := '<article class="detail reader" id="reader_${markup.esc(email.id)}" data-scroll><header><h1>${markup.esc(subject(email))}</h1>'
	out += '<button class="btn" data-event="btn_reply" title="Répondre (R)">${markup.icon('reply')}<span>Répondre</span></button></header>'
	out += '<div class="sender">${markup.avatar(name)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(email.from.address)}</span></div>'
	out += '<time class="muted">${markup.long_date(email.date)}, ${email.date.hhmm()}</time></div>'
	out += render_recipients('À', email.to) + render_recipients('Cc', email.cc)
	body := if email.body_text == '' {
		'<p class="muted">Ce message ne contient pas de texte.</p>'
	} else {
		'<div class="body">${markup.esc(email.body_text)}</div>'
	}
	return out + body + render_attachments(email.attachments) + '</article>'
}

fn render_recipients(label string, list []domain.EmailAddress) string {
	if list.len == 0 {
		return ''
	}
	names := list.map(if it.name == '' { it.address } else { '${it.name} <${it.address}>' })
	return '<p class="recipients"><span>${label}</span>${markup.esc(names.join(', '))}</p>'
}

fn render_attachments(list []domain.Attachment) string {
	if list.len == 0 {
		return ''
	}
	mut out := '<section class="attachments"><h2>Pièces jointes</h2><ul>'
	for a in list {
		out += '<li>${markup.icon('attach')}<span>${markup.esc(a.filename)}</span><span class="muted">${size_label(a.size_bytes)}</span></li>'
	}
	return out +
		'</ul><p class="muted">Leur téléchargement n\'est pas encore disponible dans Voodoo.</p></section>'
}

fn size_label(bytes i64) string {
	return if bytes < 1024 * 1024 {
		'${(bytes + 1023) / 1024} Ko'
	} else {
		'${f64(bytes) / (1024 * 1024):.1f} Mo'.replace('.', ',')
	}
}

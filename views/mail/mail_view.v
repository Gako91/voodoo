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
	return out + body + render_attachments(state, email) + '</article>'
}

fn render_recipients(label string, list []domain.EmailAddress) string {
	if list.len == 0 {
		return ''
	}
	names := list.map(if it.name == '' { it.address } else { '${it.name} <${it.address}>' })
	return '<p class="recipients"><span>${label}</span>${markup.esc(names.join(', '))}</p>'
}

fn render_attachments(state app.AppState, email domain.Email) string {
	if email.attachments.len == 0 {
		return ''
	}
	mut out := '<section class="attachments"><h2>Pièces jointes</h2><ul>'
	for i, a in email.attachments {
		name := markup.esc(a.filename)
		busy := state.is_downloading(email.id, a.id)
		disabled := if busy { ' disabled' } else { '' }
		label := if busy { 'Téléchargement…' } else { size_label(a.size_bytes) }
		icon := if busy { 'attach' } else { 'download' }
		out += '<li><button class="btn" id="download_${i}" data-event="download_${i}" title="Télécharger ${name}"${disabled}>${markup.icon(icon)}<span>${name}</span><span class="muted">${label}</span></button></li>'
	}
	return out + '</ul></section>'
}

fn size_label(bytes i64) string {
	return if bytes < 1024 * 1024 {
		'${(bytes + 1023) / 1024} Ko'
	} else {
		'${f64(bytes) / (1024 * 1024):.1f} Mo'.replace('.', ',')
	}
}

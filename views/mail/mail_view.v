module mail

import app
import views.markup

pub fn render_mail_view(state app.AppState) string {
	email := state.selected_email() or {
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
	if email.body_text == '' && email.body_html != '' {
		return out +
			'<p class="muted">Ce message est uniquement au format HTML, que Voodoo n\'affiche pas encore.</p></article>'
	}
	return out + '<div class="body">${markup.esc(email.body_text)}</div></article>'
}

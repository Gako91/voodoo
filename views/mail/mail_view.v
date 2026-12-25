module mail

import domain
import views.markup

pub struct MailDetailView {}

pub fn render_mail_view(email domain.Email) string {
	mut out := '<section class="pane"><header><h1>${markup.esc(email.subject)}</h1></header>'
	out += '<p class="meta">De : ${markup.esc(email.from.name)} &lt;${markup.esc(email.from.address)}&gt;</p>'
	out += '<p class="body">${markup.esc(email.body_text)}</p>'
	return out + '</section>'
}

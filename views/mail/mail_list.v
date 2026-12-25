module mail

import app
import domain
import views.markup

fn sender_name(email domain.Email) string {
	return if email.from.name == '' { email.from.address } else { email.from.name }
}

fn subject(email domain.Email) string {
	return if email.subject.trim_space() == '' { '(sans sujet)' } else { email.subject }
}

fn preview(text string) string {
	runes := text.fields().join(' ').runes()
	return if runes.len > 110 { runes[..110].string() + '…' } else { runes.string() }
}

pub fn render_mail_list(state app.AppState) string {
	name := folder_name(state.selected_folder_id)
	mut out := '<section class="list" aria-label="${markup.esc(name)}"><header><h1>${markup.esc(name)}</h1></header>'
	if state.emails.len == 0 {
		text := if state.selected_folder_id == 'inbox' {
			"La réception des messages n'est pas encore disponible dans Voodoo."
		} else {
			'Ce dossier est vide.'
		}
		return out + markup.empty_state(state.selected_folder_id, 'Aucun message', text) +
			'</section>'
	}
	out += markup.filter('filter_${markup.esc(state.selected_folder_id)}', 'mail_items', 'Filtrer les messages')
	out += '<div class="items" id="mail_items" data-scroll>'
	for email in state.emails {
		id := markup.esc(email.id)
		class := if email.is_read { 'item mail-item' } else { 'item mail-item unread' }
		current := if email.id == state.selected_email_id { ' aria-current="true"' } else { '' }
		unread := if email.is_read { '' } else { '<span class="sr">Non lu.</span>' }
		out += '<button class="${class}" id="email_${id}" data-event="email_${id}"${current}>'
		out += '<span class="line">${unread}<strong>${markup.esc(sender_name(email))}</strong><time>${markup.short_date(email.date)}</time></span>'
		out += '<span class="subject">${markup.esc(subject(email))}</span>'
		out += '<span class="preview">${markup.esc(preview(email.body_text))}</span></button>'
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p></div></section>'
}

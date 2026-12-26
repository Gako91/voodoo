module app

import domain
import net.urllib
import storage

// La mise en page (HTML) d'un message est lue à part, puis affichée dans un
// cadre isolé ; le texte seul reste toujours disponible.

pub fn (s AppState) wants_html() bool {
	email := s.opened_email or { return false }
	return !email.html_known && !s.reading_html && s.html_failed != email.id && s.can_move(email)
}

pub fn (s AppState) shows_html() bool {
	email := s.opened_email or { return false }
	return email.has_html && !s.plain_text
}

// take_html remet la mise en page à lire, une seule à la fois.
pub fn (mut a App) take_html() ?domain.HtmlRequest {
	if !a.state.wants_html() {
		return none
	}
	email := a.state.opened_email or { return none }
	account := a.state.account(email.account_id) or { return none }
	for folder in a.state.folders {
		if folder.id == email.folder_id {
			a.state.reading_html = true
			return domain.HtmlRequest{
				account:  account
				folder:   folder
				email_id: email.id
				uid:      email.uid
			}
		}
	}
	return none
}

// finish_html garde la mise en page. Un échec laisse le texte affiché ; il sera
// retenté à la prochaine ouverture du message.
pub fn (mut a App) finish_html(email_id string, html string, failure string) {
	a.state.reading_html = false
	mut mails := storage.new_mail_repository(&a.db)
	if failure == '' {
		mails.save_html(email_id, html) or { a.state.html_failed = email_id }
	} else {
		a.state.html_failed = email_id
	}
}

// opened_html renvoie la mise en page d'origine du message ouvert, et s'il faut
// montrer ses images distantes.
pub fn (mut a App) opened_html(id string) !(string, bool) {
	if a.state.selected_email_id != id {
		return error('ce message est fermé')
	}
	mut mails := storage.new_mail_repository(&a.db)
	return mails.body_html(id)!, a.state.remote_images
}

// write_to prépare un message pour un lien « mailto: » cliqué dans un message.
fn (mut a App) write_to(link string) {
	address := link.all_after_first(':')
	mut subject := ''
	for field in address.all_after_first('?').split('&') {
		if field.to_lower().starts_with('subject=') {
			subject = urllib.path_unescape(field.all_after('=')) or { '' }
		}
	}
	a.start_draft(domain.Draft{
		to:      urllib.path_unescape(address.all_before('?')) or { '' }
		subject: subject.replace_each(['\r', ' ', '\n', ' '])
	})
}

module app

import domain
import i18n
import net.urllib
import storage

// The layout (HTML) of a message is read separately, then shown in an isolated
// frame; the plain text always remains available.

pub fn (s AppState) wants_html() bool {
	email := s.opened_email or { return false }
	return !email.html_known && !s.reading_html && s.html_failed != email.id && s.can_move(email)
}

pub fn (s AppState) shows_html() bool {
	email := s.opened_email or { return false }
	return email.has_html && !s.plain_text
}

// take_html hands over the layout to read, one at a time.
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

// finish_html keeps the layout. A failure leaves the text on screen; it will be
// tried again the next time the message is opened.
pub fn (mut a App) finish_html(email_id string, html string, failure string) {
	a.state.reading_html = false
	mut mails := storage.new_mail_repository(&a.db)
	if failure == '' {
		mails.save_html(email_id, html) or { a.state.html_failed = email_id }
	} else {
		a.state.html_failed = email_id
	}
}

// opened_html returns the original layout of the open message, and whether its
// remote images must be shown.
pub fn (mut a App) opened_html(id string) !(string, bool) {
	if a.state.selected_email_id != id {
		return error(i18n.tr('this message is closed'))
	}
	mut mails := storage.new_mail_repository(&a.db)
	return mails.body_html(id)!, a.state.remote_images
}

// write_to prepares a message for a "mailto:" link clicked in a message.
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

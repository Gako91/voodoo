module app

import domain
import i18n
import os

// request_download queues the attachment `index` of the open message.
fn (mut a App) request_download(index int) {
	email := a.state.opened_email or { return }
	if index < 0 || index >= email.attachments.len {
		return
	}
	attachment := email.attachments[index]
	if a.state.is_downloading(email.id, attachment.id) {
		return
	}
	account := a.state.account(email.account_id) or { return }
	if account.incoming.host == '' {
		a.state.set_error(i18n.tr('This account has no IMAP server'))
		return
	}
	for folder in a.state.folders {
		if folder.id == email.folder_id {
			a.state.downloads << domain.AttachmentRequest{
				account:    account
				folder:     folder
				email_id:   email.id
				uid:        email.uid
				attachment: attachment
			}
		}
	}
}

pub fn (s AppState) is_downloading(email_id string, attachment_id string) bool {
	return s.downloads.any(it.email_id == email_id && it.attachment.id == attachment_id)
}

// take_download hands over the first pending download, one at a time.
pub fn (mut a App) take_download() ?domain.AttachmentRequest {
	if a.state.download_running || a.state.downloads.len == 0 {
		return none
	}
	a.state.download_running = true
	return a.state.downloads[0]
}

// finish_download announces the result; `path` is empty after a failure.
pub fn (mut a App) finish_download(path string, failure string) {
	request := a.state.downloads[0]
	a.state.downloads.delete(0)
	a.state.download_running = false
	if failure != '' {
		a.state.set_error(i18n.tr('"{0}" not downloaded: {1}', request.attachment.filename, failure))
	} else {
		a.state.set_success(i18n.tr('"{0}" saved in {1}', os.file_name(path), os.dir(path)))
	}
}

module app

import domain
import os

// request_download met en file la pièce jointe `index` du message ouvert.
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
		a.state.set_error("Ce compte n'a pas de serveur IMAP")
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

// take_download remet le premier téléchargement en attente, un seul à la fois.
pub fn (mut a App) take_download() ?domain.AttachmentRequest {
	if a.state.download_running || a.state.downloads.len == 0 {
		return none
	}
	a.state.download_running = true
	return a.state.downloads[0]
}

// finish_download annonce le résultat ; `path` est vide en cas d'échec.
pub fn (mut a App) finish_download(path string, failure string) {
	request := a.state.downloads[0]
	a.state.downloads.delete(0)
	a.state.download_running = false
	if failure != '' {
		a.state.set_error('« ${request.attachment.filename} » non téléchargé : ${failure}')
	} else {
		a.state.set_success('« ${os.file_name(path)} » enregistré dans ${os.dir(path)}')
	}
}

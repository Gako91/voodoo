module app

import domain
import time

fn new_test_app() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email:     'moi@example.com'
		host:      'smtp.example.com'
		imap_host: 'imap.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	return a
}

fn mail(uid int, is_read bool) domain.Email {
	return domain.Email{
		id:          'acc/INBOX#${uid}'
		uid:         u32(uid)
		account_id:  'acc'
		folder_id:   'acc/INBOX'
		subject:     'Message ${uid}'
		body_text:   'x'.repeat(1000)
		to:          [domain.EmailAddress{'Zoé', 'zoe@example.com'}]
		reply_to:    [domain.EmailAddress{'', 'liste@example.com'}]
		attachments: [domain.Attachment{ filename: 'été.pdf', size_bytes: 2048 }]
		date:        time.unix(1_700_000_000 + uid)
		created_at:  time.now()
		is_read:     is_read
	}
}

fn snapshot(validity int, first_uid int, flags []domain.MessageFlags, emails []domain.Email) domain.AccountSnapshot {
	return domain.AccountSnapshot{
		account_id: 'acc'
		folders:    [
			domain.Folder{ id: 'acc/INBOX', account_id: 'acc', name: 'INBOX', folder_type: .inbox, remote_path: 'INBOX' },
			domain.Folder{ id: 'acc/Projets', account_id: 'acc', name: 'Projets', folder_type: .custom, remote_path: 'Projets' },
		]
		updates:    [
			domain.MailboxUpdate{ folder_id: 'acc/INBOX', uid_validity: u32(validity), first_uid: u32(first_uid), flags: flags, emails: emails },
		]
	}
}

fn sync(mut a App, s domain.AccountSnapshot) ! {
	a.request_sync()
	assert a.take_sync_requests()!.len == 1
	a.request_sync()
	assert a.take_sync_requests()!.len == 0, 'une seule réception à la fois'
	a.state.sync_pending = false
	a.finish_sync([s], [])
	assert a.state.sync_error == ''
	a.handle('refresh')
}

fn test_messages_follow_the_server() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }, domain.MessageFlags{ uid: 2 },
		domain.MessageFlags{ uid: 3, is_read: true }], [mail(1, false), mail(2, false), mail(3, true)]))!
	assert a.state.selected_folder_id == 'acc/INBOX'
	assert a.state.emails.map(it.uid) == [u32(3), 2, 1]
	assert a.state.emails[0].body_text.len == 300
	assert a.state.unread['acc/INBOX'] == 2

	a.handle('email_acc/INBOX#1')
	opened := a.state.opened_email or { panic('message attendu') }
	assert opened.body_text.len == 1000
	assert opened.to[0].name == 'Zoé'
	assert opened.attachments[0].filename == 'été.pdf'
	assert a.state.unread['acc/INBOX'] == 1

	// Lu ici mais pas sur le serveur : il reste lu. 2 est supprimé, 3 redevient non lu.
	a.request_sync()
	requests := a.take_sync_requests()!
	assert requests[0].known['acc/INBOX'].uid_validity == 1
	assert requests[0].known['acc/INBOX'].uids.len == 3
	a.finish_sync([snapshot(1, 1, [domain.MessageFlags{ uid: 1 }, domain.MessageFlags{ uid: 3 }], [])], [])
	a.handle('refresh')
	assert a.state.emails.map(it.uid) == [u32(3), 1]
	assert a.state.emails.map(it.is_read) == [false, true]

	// Hors de la fenêtre lue, un ancien message est conservé.
	sync(mut a, snapshot(1, 3, [domain.MessageFlags{ uid: 3 }], []))!
	assert a.state.emails.len == 2

	a.handle('btn_reply')
	assert a.state.draft.to == 'liste@example.com'

	// Dossier renuméroté : tout est relu.
	sync(mut a, snapshot(2, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)]))!
	a.handle('nav_mail')
	assert a.state.emails.len == 1
	assert !a.state.emails[0].is_read
}

fn test_failed_sync_keeps_mail() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)]))!
	a.request_sync()
	a.take_sync_requests()!
	a.finish_sync([], ['panne'])
	a.handle('refresh')
	assert a.state.sync_error == 'panne'
	assert !a.state.is_syncing
	assert a.state.emails.len == 1
}

fn test_unread_folder_is_requested_when_opened() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [], []))!
	a.handle('folder_acc/INBOX')
	assert !a.state.sync_pending
	a.handle('folder_acc/Projets')
	assert a.state.sync_pending
	assert a.take_sync_requests()![0].folder_id == 'acc/Projets'
}

fn test_account_changes_drop_local_mail() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)]))!
	a.handle('edit_account_acc')
	assert a.state.account_form.imap_host == 'imap.example.com'
	a.state.account_form.name = 'Moi'
	account := a.state.accounts[0]
	a.save_account(a.state.account_form.apply(account)!)!
	a.handle('refresh')
	assert a.state.emails.len == 1, 'changer de nom ne perd rien'

	a.request_sync()
	a.take_sync_requests()!
	a.remove_account('acc')!
	a.finish_sync([snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)])], [])
	a.handle('refresh')
	assert a.state.emails.len == 0
	assert a.state.folders.len == 0, 'un compte supprimé ne revient pas'
}

fn test_attachment_downloads_are_queued() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)]))!
	a.handle('download_0')
	assert a.state.downloads.len == 0, 'aucun message ouvert'
	a.handle('email_acc/INBOX#1')
	a.handle('download_7')
	assert a.state.downloads.len == 0
	a.handle('download_0')
	a.handle('download_0')
	assert a.state.downloads.len == 1
	request := a.take_download() or { panic('téléchargement attendu') }
	assert request.uid == 1
	assert request.folder.uid_validity == 1
	assert request.attachment.filename == 'été.pdf'
	assert a.take_download() == none
	a.finish_download('', 'panne')
	assert a.state.status_kind == .error
	assert a.state.downloads.len == 0
}

module app

import domain
import storage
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
		source:     domain.ServerConfig{
			host:     'imap.example.com'
			username: 'moi@example.com'
		}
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

fn test_mail_from_a_replaced_server_is_dropped() {
	mut a := new_test_app()!
	late := snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)])
	a.request_sync()
	assert a.take_sync_requests()!.len == 1
	// Le compte change de serveur pendant la réception.
	a.handle('edit_account_acc')
	a.state.account_form.imap_host = 'imap.autre.example'
	a.save_account(a.state.account_form.apply(a.state.accounts[0])!)!
	a.finish_sync([late], [])
	a.handle('refresh')
	assert a.state.emails.len == 0, "l'ancienne boîte ne se mélange pas à la nouvelle"
	assert a.state.folders.len == 0
	assert a.state.wants_sync(), 'la nouvelle boîte est lue ensuite'
}

fn test_port_change_during_sync_keeps_mail() {
	mut a := new_test_app()!
	a.request_sync()
	assert a.take_sync_requests()!.len == 1
	a.handle('edit_account_acc')
	a.state.account_form.imap_port = '143'
	a.state.account_form.imap_security = 'starttls'
	a.save_account(a.state.account_form.apply(a.state.accounts[0])!)!
	a.finish_sync([snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)])],
		[])
	a.handle('refresh')
	assert a.state.emails.len == 1
}

fn test_sync_error_cleared_only_when_no_receiving_account_remains() {
	mut a := new_test_app()!
	form := domain.AccountForm{
		email:     'autre@example.com'
		host:      'smtp.example.com'
		imap_host: 'imap.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc2' })!)!
	a.state.sync_error = 'panne'
	a.remove_account('acc')!
	assert a.state.sync_error == 'panne', 'un autre compte IMAP existe encore'
	a.remove_account('acc2')!
	assert a.state.sync_error == ''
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

fn opened_mail() !App {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }, domain.MessageFlags{ uid: 2 }],
		[mail(1, false), mail(2, false)]))!
	assert !a.state.wants_mark()
	a.handle('email_acc/INBOX#1')
	return a
}

fn test_reading_is_reported_once() {
	mut a := opened_mail()!
	assert a.state.wants_mark()
	requests := a.take_marks()!
	assert requests.len == 1
	assert requests[0].marks.len == 1
	assert requests[0].marks[0].uids == [u32(1)]
	assert requests[0].marks[0].folder.uid_validity == 1

	// Pendant l'envoi : ni réception ni second envoi, mais la lecture continue.
	a.request_sync()
	assert !a.state.wants_sync()
	assert a.take_sync_requests()!.len == 0
	a.handle('email_acc/INBOX#2')
	assert a.take_marks()!.len == 0

	a.finish_marks(requests[0].marks, [])
	assert a.state.wants_sync()
	next := a.take_marks()!
	assert next[0].marks[0].uids == [u32(2)]
	a.finish_marks(next[0].marks, [])
	a.handle('email_acc/INBOX#1')
	assert !a.state.wants_mark(), 'un message déjà lu ne demande rien'

	// Remis « non lu » depuis un autre appareil : Voodoo suit le serveur.
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 },
		domain.MessageFlags{ uid: 2, is_read: true }],
		[]))!
	assert a.state.unread['acc/INBOX'] == 1
	assert !a.state.wants_mark()
}

fn test_failed_report_is_retried_after_next_sync() {
	mut a := opened_mail()!
	a.take_marks()!
	a.finish_marks([], ['panne'])
	assert a.state.status_kind == .error
	assert !a.state.wants_mark(), 'pas de nouvel essai en boucle'
	a.state.set_status('')

	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }, domain.MessageFlags{ uid: 2 }],
		[]))!
	assert a.state.unread['acc/INBOX'] == 1, 'le message reste lu ici'
	assert a.take_marks()![0].marks[0].uids == [u32(1)]
	a.finish_marks([], ['panne'])
	assert a.state.status_message == '', 'le même échec n est annoncé qu une fois'
}

fn test_no_report_during_reception() {
	mut a := opened_mail()!
	a.request_sync()
	a.take_sync_requests()!
	assert !a.state.wants_mark()
	assert a.take_marks()!.len == 0
	a.finish_sync([], ['panne'])
	assert a.state.wants_mark()
}

fn test_sent_folder_is_read_again_after_a_copy() {
	mut a := new_test_app()!
	base := snapshot(1, 1, [], [])
	mut folders := base.folders.clone()
	folders << domain.Folder{ id: 'acc/Sent', account_id: 'acc', name: 'Sent', folder_type: .sent, remote_path: 'Sent' }
	sent := domain.AccountSnapshot{
		...base
		folders: folders
		updates: [domain.MailboxUpdate{ folder_id: 'acc/Sent', uid_validity: 1, first_uid: 1 }]
	}
	sync(mut a, sent)!
	a.handle('folder_acc/Sent')
	assert !a.state.sync_pending
	a.handle('folder_acc/INBOX')
	a.state.sync_pending = false

	a.finish_copy('acc', '')
	assert !a.state.sync_pending
	a.handle('folder_acc/Sent')
	assert a.state.sync_pending, 'la copie doit apparaître'

	// Dossier déjà affiché : il est relu aussitôt.
	sync(mut a, sent)!
	assert !a.state.sync_pending
	a.finish_copy('acc', '')
	assert a.state.sync_pending

	a.finish_copy('acc', 'panne')
	assert a.state.status_kind == .error
	assert a.state.status_message.starts_with('Message bien envoyé')
}

fn test_load_more_shows_local_mail_then_asks_the_server() {
	mut a := new_test_app()!
	count := emails_per_page + 20
	base := snapshot(1, 101, []domain.MessageFlags{len: count, init: domain.MessageFlags{ uid: u32(index + 101) }},
		[]domain.Email{len: count, init: mail(index + 101, true)})
	sync(mut a, domain.AccountSnapshot{
		...base
		updates: [domain.MailboxUpdate{ ...base.updates[0], has_older: true }]
	})!
	assert a.state.emails.len == emails_per_page
	assert a.state.can_load_more()

	a.handle('btn_load_more')
	assert a.state.emails.len == count
	assert !a.state.sync_pending, 'la base suffisait'

	// Demandé pendant une réception : la suivante s'en charge.
	a.request_sync()
	assert !a.take_sync_requests()![0].load_older
	a.handle('btn_load_more')
	assert a.state.is_loading_older()
	a.finish_sync([], [])
	assert a.state.is_loading_older()
	request := a.take_sync_requests()![0]
	assert request.load_older
	assert request.folder_id == 'acc/INBOX'
	assert a.state.is_loading_older()

	a.finish_sync([
		domain.AccountSnapshot{
			...base
			updates: [
				domain.MailboxUpdate{
					...base.updates[0]
					first_uid: 1
					flags:     []domain.MessageFlags{len: count + 100, init: domain.MessageFlags{ uid: u32(index + 1) }}
					emails:    []domain.Email{len: 100, init: mail(index + 1, true)}
				},
			]
		},
	], [])
	a.handle('refresh')
	assert !a.state.is_loading_older()
	assert a.state.emails.len == count + 100
	assert !a.state.can_load_more(), 'tout est chargé'

	a.handle('folder_acc/INBOX')
	assert a.state.emails.len == emails_per_page
}

fn test_search_covers_every_folder_then_returns() {
	mut a := new_test_app()!
	other := domain.Email{
		...mail(9, false)
		id:        'acc/Projets#9'
		folder_id: 'acc/Projets'
		body_text: 'x '.repeat(400) + 'Devis été'
	}
	received := snapshot(1, 1, [domain.MessageFlags{ uid: 1 }], [mail(1, false)])
	project := domain.MailboxUpdate{
		folder_id:    'acc/Projets'
		uid_validity: 1
		first_uid:    1
		flags:        [domain.MessageFlags{ uid: 9 }]
		emails:       [other]
	}
	sync(mut a, domain.AccountSnapshot{
		...received
		updates: [received.updates[0], project]
	})!
	assert a.state.emails.map(it.uid) == [u32(1)]

	a.handle('find_ ete devis ')
	assert a.state.search == 'ete devis'
	assert a.state.emails.map(it.id) == ['acc/Projets#9']
	assert !a.state.can_load_more()

	// Un résultat s'ouvre et se supprime comme dans son dossier.
	a.handle('email_acc/Projets#9')
	assert a.state.opened_email != none
	assert a.state.selected_folder_id == 'acc/INBOX'
	a.handle('btn_delete_mail')
	assert a.state.moves.len == 1
	assert a.state.moves[0].folder.id == 'acc/Projets'
	assert a.state.emails.len == 0

	a.handle('btn_close_search')
	assert !a.state.is_searching()
	assert a.state.emails.map(it.uid) == [u32(1)]
	a.handle('find_message')
	a.handle('folder_acc/Projets')
	assert !a.state.is_searching()
	a.handle('find_')
	assert !a.state.is_searching()
	a.close()
}

fn test_server_search_leaves_no_gap_in_the_folder() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 50, [domain.MessageFlags{ uid: 50 }], [mail(50, false)]))!
	a.handle('btn_search_server')
	assert !a.state.wants_server_search(), 'aucune recherche en cours'
	a.handle('find_message')
	a.handle('btn_search_server')
	job := a.take_search()!
	assert job.requests.len == 1
	assert job.requests[0].query.words == ['message']
	assert job.requests[0].known['acc/INBOX'].uids == [u32(50)]
	assert a.take_search()!.requests.len == 0, 'une seule recherche à la fois'

	found := domain.FoundMail{
		account_id: 'acc'
		source:     snapshot(1, 1, [], []).source
		has_more:   true
		mailboxes:  [
			domain.FoundMailbox{
				folder:       snapshot(1, 1, [], []).folders[0]
				uid_validity: 1
				// Le mot n'est que dans ce que Voodoo ne lit pas.
				emails:       [
					domain.Email{ ...mail(7, false), subject: 'Autre', body_text: 'x' },
					mail(50, true),
				]
				matches:      [
					u32(7),
					50,
				]
			},
			domain.FoundMailbox{
				folder:       snapshot(1, 1, [], []).folders[1]
				uid_validity: 9
				emails:       [domain.Email{ ...mail(3, false), id: 'acc/Projets#3', folder_id: 'acc/Projets' }]
				matches:      [u32(3)]
			},
		]
	}
	a.finish_search(job.number, [found], [])
	a.handle('refresh')
	assert a.state.emails.map(it.uid) == [u32(50), 7, 3]
	assert a.state.can_search_server(), 'la suite peut être demandée'
	assert a.state.unread['acc/INBOX'] == 1

	// Ouvrir un résultat suffit pour le lire, le déplacer ou le supprimer.
	a.handle('email_acc/Projets#3')
	assert a.state.folders.filter(it.id == 'acc/Projets')[0].uid_validity == 9
	a.handle('btn_close_search')
	assert a.state.emails.map(it.uid) == [u32(50)], 'la liste du dossier reste continue'
	mut repo := storage.new_folder_repository(&a.db)
	known := repo.known('acc/INBOX')!
	assert known.uids == [u32(50)] && known.apart == [u32(7)]

	// « Charger plus » finit par atteindre le message : il rejoint les autres.
	sync(mut a, snapshot(1, 7, [domain.MessageFlags{ uid: 7 }, domain.MessageFlags{ uid: 50 }],
		[mail(7, false)]))!
	assert a.state.emails.map(it.uid) == [u32(50), 7]

	// Une recherche quittée n'affiche plus rien, et un message effacé disparaît.
	a.handle('find_message')
	a.handle('btn_search_server')
	late := a.take_search()!
	a.handle('btn_close_search')
	assert !a.state.expects_search(late.number)
	a.finish_search(late.number, [
		domain.FoundMail{
			...found
			mailboxes: [
				domain.FoundMailbox{
					folder:       snapshot(1, 1, [], []).folders[1]
					uid_validity: 9
					checked:      [u32(3)]
				},
			]
		},
	], ['panne'])
	assert a.state.server_failure == ''
	assert repo.known('acc/Projets')!.apart == []
	a.close()
}

fn test_reply_uses_the_receiving_account_and_thread() {
	mut a := new_test_app()!
	other := domain.AccountForm{
		email: 'autre@example.com'
		host:  'smtp.example.com'
	}
	a.save_account(other.apply(domain.Account{ id: 'aaa' })!)!
	original := domain.Email{
		...mail(1, true)
		message_id:  '<b@x>'
		in_reply_to: '<a@x>'
	}
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1, is_read: true }], [original]))!
	a.handle('email_acc/INBOX#1')
	a.handle('btn_reply')
	assert a.state.draft.account_id == 'acc'
	a.handle('btn_send_mail')
	job := a.take_send_job() or { panic('envoi attendu') }
	assert job.account.id == 'acc'
	email := job.draft.to_email(job.account)!
	assert email.in_reply_to == '<b@x>'
	assert email.references == ['<a@x>', '<b@x>']
	a.finish_send('réseau')

	// Vidée de son contenu, la réponse ne suit plus la conversation.
	a.apply_fields({
		'compose_to':      ''
		'compose_subject': ''
		'compose_body':    ''
	})
	a.handle('nav_mail')
	a.handle('btn_compose')
	assert a.state.draft.in_reply_to == ''
	assert a.state.draft.references.len == 0
	a.close()
}

fn test_only_real_arrivals_are_announced() {
	mut a := new_test_app()!
	flags := [domain.MessageFlags{ uid: 5 }, domain.MessageFlags{ uid: 6 }]
	sync(mut a, snapshot(1, 5, flags, [mail(5, false), mail(6, false)]))!
	assert a.take_notice() == none, 'première lecture du dossier'

	// Anciens messages chargés à la demande, et message déjà lu ailleurs.
	sync(mut a, snapshot(1, 1, flags, [mail(2, false), mail(7, true)]))!
	assert a.take_notice() == none

	hostile := domain.Email{
		...mail(8, false)
		subject: 'Un\r\n deux\0'
		from:    domain.EmailAddress{'', 'zoe@example.com'}
	}
	sync(mut a, snapshot(1, 5, flags, [hostile]))!
	one := a.take_notice() or { panic('annonce attendue') }
	assert one == MailNotice{'acc/INBOX#8', 'zoe@example.com', 'Un deux'}
	assert a.take_notice() == none, 'une seule fois'

	a.handle('nav_calendar')
	a.handle('show_mail_' + one.email_id)
	opened := a.state.opened_email or { panic('message attendu') }
	assert opened.uid == 8 && opened.is_read
	assert a.state.current_view == .mail
	a.state.mark_pending = false

	sync(mut a, snapshot(1, 5, flags, [9, 10, 11, 12, 13].map(mail(it, false))))!
	several := a.take_notice() or { panic('annonce attendue') }
	assert several.title == '5 nouveaux messages'
	assert several.email_id == ''
	assert several.body.split_into_lines().len == 5
	assert several.body.starts_with('Nouveau message : Message 13\n')
	a.handle('show_mail_')
	assert a.state.selected_folder_id == 'acc/INBOX'

	// Le serveur a renuméroté : rien n'est vraiment nouveau.
	sync(mut a, snapshot(2, 1, [domain.MessageFlags{ uid: 20 }], [mail(20, false)]))!
	assert a.take_notice() == none

	a.handle('notify_off')
	sync(mut a, snapshot(2, 1, [domain.MessageFlags{ uid: 21 }], [mail(21, false)]))!
	assert a.take_notice() == none
	assert a.db.get_setting('notifications')! == 'off'
	a.handle('notify_on')
	assert a.take_notice() == none, 'les messages passés sous silence le restent'
	a.close()
}

fn test_layout_is_read_once_then_shown() {
	mut a := new_test_app()!
	sync(mut a, snapshot(1, 1, [domain.MessageFlags{ uid: 1 }, domain.MessageFlags{ uid: 2 }],
		[mail(1, true), mail(2, true)]))!
	assert a.take_html() == none, 'aucun message ouvert'
	a.handle('email_acc/INBOX#1')
	assert a.state.wants_html() && !a.state.shows_html()
	request := a.take_html() or { panic('lecture attendue') }
	assert request.uid == 1 && request.folder.id == 'acc/INBOX'
	assert a.take_html() == none, 'une seule à la fois'

	// Le message fermé entre-temps garde quand même sa mise en page.
	a.handle('email_acc/INBOX#2')
	a.finish_html('acc/INBOX#1', '<p>un</p>', '')
	a.handle('refresh')
	assert !a.state.shows_html()
	a.take_html() or { panic('lecture attendue') }
	a.finish_html('acc/INBOX#2', '', 'panne')
	a.handle('refresh')
	assert !a.state.wants_html(), 'pas de nouvel essai en boucle'

	a.handle('email_acc/INBOX#1')
	assert a.state.shows_html() && !a.state.wants_html()
	html, images := a.opened_html('acc/INBOX#1')!
	assert html == '<p>un</p>' && !images
	if _, _ := a.opened_html('acc/INBOX#2') {
		assert false
	}
	a.handle('btn_images')
	_, shown := a.opened_html('acc/INBOX#1')!
	assert shown
	a.handle('btn_plain_text')
	assert !a.state.shows_html()
	a.handle('email_acc/INBOX#2')
	assert a.state.wants_html(), 'rouvert : nouvel essai'
	a.handle('email_acc/INBOX#1')
	assert a.state.shows_html() && !a.state.remote_images, 'accord donné pour une seule ouverture'
	a.close()
}

fn test_mail_links_start_a_draft() {
	mut a := new_test_app()!
	a.handle('mailto:zoe%2Bvoodoo@example.com?cc=intrus@x&Subject=D%C3%A9sinscription%0D%0ABcc:x')
	assert a.state.current_view == .compose
	assert a.state.draft.to == 'zoe+voodoo@example.com'
	assert a.state.draft.subject == 'Désinscription  Bcc:x'
	assert a.state.draft.cc == '' && a.state.draft.bcc == ''
	a.close()
}

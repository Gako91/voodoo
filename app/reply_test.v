module app

import domain
import storage

fn person(address string) domain.EmailAddress {
	return domain.EmailAddress{
		address: address
	}
}

fn app_with(email domain.Email) !App {
	mut a := new_application(':memory:')!
	for id in ['a', 'b'] {
		a.save_account(domain.Account{
			id:            id
			email_address: '${id}@moi.fr'
			incoming:      domain.ServerConfig{
				host: 'imap.moi.fr'
			}
		})!
	}
	mut folders := storage.new_folder_repository(&a.db)
	folders.save_folder(domain.Folder{ id: 'a/in', account_id: 'a', folder_type: .inbox })!
	mut mails := storage.new_mail_repository(&a.db)
	mails.save_email(domain.Email{ ...email, id: 'a/in#1', uid: 1, account_id: 'a', folder_id: 'a/in' })!
	a.handle('refresh')
	a.handle('email_a/in#1')
	return a
}

fn test_reply_all_writes_once_to_everyone_else() {
	mut a := app_with(domain.Email{
		message_id: '<1@x>'
		subject:    'Devis'
		from:       person('paul@x.fr')
		to:         [person('A@moi.fr'), person('zoe@x.fr'), person('Paul@x.fr')]
		cc:         [person('ZOE@x.fr'), person('b@moi.fr'), person('luc@x.fr'), person('groupe')]
	})!
	defer {
		a.close()
	}
	assert a.state.can_reply_all(a.state.opened_email?)
	a.handle('btn_reply_all')
	draft := a.state.draft
	assert draft.to == 'paul@x.fr, zoe@x.fr' && draft.cc == 'luc@x.fr'
	assert draft.subject == 'Re: Devis' && draft.in_reply_to == '<1@x>' && draft.account_id == 'a'
}

fn test_reply_all_is_offered_only_when_useful() {
	mut a := app_with(from: person('paul@x.fr'), to: [person('a@moi.fr')])!
	assert !a.state.can_reply_all(a.state.opened_email?)
	a.close()
	// Message envoyé : la réponse va à ses destinataires.
	a = app_with(from: person('a@moi.fr'), to: [person('zoe@x.fr')])!
	a.handle('btn_reply_all')
	assert a.state.draft.to == 'zoe@x.fr'
	a.close()
	a = app_with(from: person('a@moi.fr'), to: [person('a@moi.fr')])!
	assert !a.state.can_reply_all(a.state.opened_email?)
	a.close()
}

fn test_forward_keeps_text_and_files() {
	mut a := app_with(
		message_id:  '<1@x>'
		subject:     'Devis'
		from:        domain.EmailAddress{'Paul', 'paul@x.fr'}
		to:          [person('a@moi.fr')]
		body_text:   'Bonjour'
		attachments: [
			domain.Attachment{ id: '2', filename: 'plan.pdf', size_bytes: 2048 },
			domain.Attachment{
				id:         '3'
				filename:   'photo.png'
				size_bytes: 10
			},
		]
	)!
	defer {
		a.close()
	}
	a.handle('btn_forward')
	assert a.state.current_view == .compose
	assert a.state.draft.to == '' && a.state.draft.subject == 'Fwd: Devis'
	assert a.state.draft.in_reply_to == ''
	assert a.state.draft.body.contains('De : Paul <paul@x.fr>')
	assert a.state.draft.body.ends_with('\n\nBonjour')
	a.handle('detach_1')
	a.apply_fields({
		'compose_to': 'zoe@x.fr'
	})
	a.handle('btn_send_mail')
	job := a.take_send_job() or { panic(a.state.status_message) }
	assert job.files.map(it.attachment.id) == ['2']
	assert job.files[0].uid == 1 && job.files[0].folder.id == 'a/in'
	a.finish_send('panne')
	assert a.state.draft.attachments.len == 1

	// Le message d'origine disparaît avant l'envoi.
	mut mails := storage.new_mail_repository(&a.db)
	mails.delete_email('a/in#1')!
	a.handle('btn_send_mail')
	assert !a.state.is_busy && a.state.status_message.contains('plan.pdf')
	a.handle('detach_0')
	a.handle('btn_send_mail')
	assert a.state.is_busy
}

module app

import domain
import storage

fn new_test_app() !App {
	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		name:  'Moi'
		email: 'moi@example.com'
		host:  'smtp.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	return a
}

fn test_account_is_stored_and_removed() {
	mut a := new_test_app()!
	a.state.accounts = []
	a.reload_accounts()!
	account := a.state.accounts[0]
	assert account.email_address == 'moi@example.com'
	assert account.outgoing.port == 465
	assert account.outgoing.security == .ssl_tls
	assert account.outgoing.username == 'moi@example.com'
	a.remove_account('acc')!
	assert a.state.accounts.len == 0
}

fn test_invalid_account_forms_are_refused() {
	valid := domain.AccountForm{ email: 'a@b.fr', host: 'smtp.b.fr' }
	valid.apply(domain.Account{})!
	for form in [
		domain.AccountForm{ ...valid, email: 'pas une adresse' },
		domain.AccountForm{ ...valid, host: '' },
		domain.AccountForm{ ...valid, port: '99999' },
		domain.AccountForm{ ...valid, security: 'none' },
		domain.AccountForm{ ...valid, imap_host: 'imap.b.fr', imap_security: 'none' },
	] {
		if _ := form.apply(domain.Account{}) {
			assert false, form.str()
		}
	}
}

fn test_compose_without_account_opens_settings() {
	mut a := new_application(':memory:')!
	a.open_compose()
	assert a.state.current_view == .settings
	assert a.state.adding_account
}

fn test_failed_send_keeps_draft_and_success_clears_it() {
	mut a := new_test_app()!
	a.open_compose()
	if _ := a.queue_send() {
		assert false, 'un destinataire est obligatoire'
	}
	a.apply_fields({
		'compose_to':   '"Dupont, Jean" <jean@example.com>, b@example.com'
		'compose_body': 'Bonjour'
	})
	a.queue_send()!
	if _ := a.queue_send() {
		assert false, 'double envoi'
	}
	job := a.take_send_job() or { panic('envoi attendu') }
	email := job.draft.to_email(job.account)!
	assert email.to.len == 2
	assert email.to[0].name == 'Dupont, Jean'
	assert a.take_send_job() == none

	a.apply_fields({
		'compose_body': 'modifié pendant envoi'
	})
	a.finish_send('panne')
	assert a.state.draft.body == 'Bonjour'
	assert a.state.current_view == .compose
	assert a.state.status_message.contains('panne')

	a.queue_send()!
	a.take_send_job() or { panic('envoi attendu') }
	a.finish_send('')
	assert a.state.draft == domain.Draft{}
	assert a.state.current_view == .mail
}

fn test_new_message_leaves_from_the_shown_account() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	mut folders := storage.new_folder_repository(&a.db)
	for id in ['a', 'b'] {
		a.save_account(domain.Account{ id: id, email_address: '${id}@x.fr' })!
		folders.save_folder(domain.Folder{ id: '${id}/in', account_id: id, folder_type: .inbox })!
	}
	a.reload_folders()!
	a.handle('folder_b/in')
	a.handle('btn_compose')
	assert a.state.draft.account_id == 'b'
	a.handle('folder_a/in')
	a.handle('btn_compose')
	assert a.state.draft.account_id == 'a'
	// Un message commencé garde son expéditeur.
	a.apply_fields({
		'compose_subject': 'Bonjour'
	})
	a.handle('folder_b/in')
	a.handle('btn_compose')
	assert a.state.draft.account_id == 'a'
}

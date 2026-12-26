module app

import domain
import os

fn reopen(mut a App, path string) !App {
	a.close()
	return new_application(path)!
}

fn test_draft_survives_restart() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_brouillon_${os.getpid()}.db')
	file := path + '.txt'
	os.write_file(file, 'abc')!
	defer {
		for name in [path, file, path + '-wal', path + '-shm'] {
			os.rm(name) or {}
		}
	}
	mut a := new_application(path)!
	form := domain.AccountForm{
		email: 'moi@example.com'
		host:  'smtp.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.handle('btn_compose')
	a.apply_fields({
		'compose_from':    'acc'
		'compose_to':      'jean@example.com'
		'compose_bcc':     'cache@example.com'
		'compose_subject': 'Été "cité"'
		'compose_body':    'Ligne 1\n\n  Ligne 2 🎉'
	})
	a.save_draft()!
	a.attach_files([file])!
	draft := a.state.draft

	a = reopen(mut a, path)!
	assert a.state.draft == draft

	// Un échec garde le brouillon, même si Voodoo est fermé pendant l'envoi.
	a.handle('btn_send_mail')
	a.take_send_job() or { panic('envoi attendu') }
	a = reopen(mut a, path)!
	assert a.state.draft == draft
	assert !a.state.is_busy

	// Un message envoyé ne doit pas revenir.
	a.handle('btn_send_mail')
	a.take_send_job() or { panic('envoi attendu') }
	a.finish_send('')
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()

	a.handle('btn_compose')
	a.apply_fields({
		'compose_body': 'à jeter'
	})
	a.handle('nav_calendar')
	a = reopen(mut a, path)!
	assert a.state.draft.body == 'à jeter'
	a.handle('btn_discard_draft')
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()

	// Un brouillon d'une version antérieure reste lisible.
	a.db.set_setting('draft', '{"account_id":"acc","to":"jean@example.com","cc":"","bcc":"","subject":"S","body":"B","attachments":[]}')!
	a = reopen(mut a, path)!
	assert a.state.draft.subject == 'S'
	assert a.state.draft.in_reply_to == ''

	// Un brouillon abîmé n'empêche pas Voodoo de démarrer.
	a.db.set_setting('draft', '{"to": ')!
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()
	a.close()
}

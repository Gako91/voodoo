module app

import domain
import os

fn reopen(mut a App, path string) !App {
	a.close()
	return new_application(path)!
}

fn test_draft_survives_restart() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_draft_${os.getpid()}.db')
	file := path + '.txt'
	os.write_file(file, 'abc')!
	defer {
		for name in [path, file, path + '-wal', path + '-shm'] {
			os.rm(name) or {}
		}
	}
	mut a := new_application(path)!
	form := domain.AccountForm{
		email: 'me@example.com'
		host:  'smtp.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.handle('btn_compose')
	a.apply_fields({
		'compose_from':    'acc'
		'compose_to':      'jean@example.com'
		'compose_bcc':     'hidden@example.com'
		'compose_subject': 'Été "cité"'
		'compose_body':    'Line 1\n\n  Line 2 🎉'
	})
	a.save_draft()!
	a.attach_files([file])!
	draft := a.state.draft

	a = reopen(mut a, path)!
	assert a.state.draft == draft

	// A failure keeps the draft, even if Voodoo is closed while sending.
	a.handle('btn_send_mail')
	a.take_send_job() or { panic('expected a request') }
	a = reopen(mut a, path)!
	assert a.state.draft == draft
	assert !a.state.is_busy

	// A message that was sent must not come back.
	a.handle('btn_send_mail')
	a.take_send_job() or { panic('expected a request') }
	a.finish_send('')
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()

	a.handle('btn_compose')
	a.apply_fields({
		'compose_body': 'to discard'
	})
	a.handle('nav_calendar')
	a = reopen(mut a, path)!
	assert a.state.draft.body == 'to discard'
	a.handle('btn_discard_draft')
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()

	// A draft from an earlier version remains readable.
	a.db.set_setting('draft', '{"account_id":"acc","to":"jean@example.com","cc":"","bcc":"","subject":"S","body":"B","attachments":[]}')!
	a = reopen(mut a, path)!
	assert a.state.draft.subject == 'S'
	assert a.state.draft.in_reply_to == ''

	// A damaged draft does not prevent Voodoo from starting.
	a.db.set_setting('draft', '{"to": ')!
	a = reopen(mut a, path)!
	assert a.state.draft.is_empty()
	a.close()
}

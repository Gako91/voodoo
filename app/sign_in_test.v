module app

import domain

fn test_first_sign_in_asks_for_the_client_once() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	a.handle('btn_add_account')
	a.handle('sign_in_google')
	assert !a.state.wants_sign_in(), 'Voodoo is not registered yet'
	a.handle('btn_sign_in')
	assert a.state.status_kind == .error
	a.apply_fields({
		'account_client_id': ' voodoo '
	})
	a.handle('btn_sign_in')
	job := a.take_sign_in() or { panic('expected a sign-in') }
	assert job.client_id == 'voodoo'
	assert job.provider == .google
	assert a.take_sign_in() == none, 'one at a time'

	// After a failure, the settings can be edited again.
	a.finish_sign_in(job.number, 'refused')
	assert a.state.status_message == 'Sign-in failed: refused'
	assert !a.state.wants_sign_in()

	// Next time, the sign-in starts at once.
	a.handle('btn_cancel_account')
	a.handle('sign_in_google')
	second := a.take_sign_in() or { panic('expected a sign-in') }
	a.handle('btn_cancel_account')
	assert !a.state.expects_sign_in(second.number)
	a.handle('sign_in_google')
	assert !a.state.expects_sign_in(second.number), 'a cancelled sign-in does not come back'
	a.state.set_status('')
	a.finish_sign_in(second.number, 'sign-in cancelled')
	assert a.state.status_message == ''
	assert a.state.wants_sign_in(), 'the new sign-in waits for its turn'
}

fn test_signed_in_account() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	server := domain.ServerConfig{
		host:       'imap.gmail.com'
		port:       993
		security:   .ssl_tls
		username:   'me@gmail.com'
		uses_token: true
	}
	a.save_account(domain.Account{
		id:            'acc'
		email_address: 'me@gmail.com'
		provider:      .google
		incoming:      server
		outgoing:      server
	})!
	saved := a.state.accounts[0]
	assert saved.provider == .google
	assert saved.incoming.uses_token && saved.outgoing.uses_token

	assert a.state.signed_in_account(SignInJob{}, 'Me@gmail.com', 'Me@gmail.com')!.id == 'acc'
	assert a.state.signed_in_account(SignInJob{}, 'other@gmail.com', 'other@gmail.com')!.id == ''
	again := SignInJob{
		account_id: 'acc'
	}
	assert a.state.signed_in_account(again, 'me@gmail.com', 'me@gmail.com')!.id == 'acc'
	if _ := a.state.signed_in_account(again, 'other@gmail.com', 'other@gmail.com') {
		assert false, 'another account must not replace this one'
	}

	// Only the name of such an account can be edited.
	a.handle('edit_account_acc')
	a.apply_fields({
		'account_name': 'Personal'
	})
	changed := a.state.account_form.apply(saved)!
	assert changed.name == 'Personal'
	assert changed.incoming == saved.incoming
}

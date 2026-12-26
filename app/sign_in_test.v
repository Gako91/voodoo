module app

import domain

fn test_first_sign_in_asks_for_the_client_once() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	a.handle('btn_add_account')
	a.handle('sign_in_google')
	assert !a.state.wants_sign_in(), 'Voodoo n’est pas encore déclaré'
	a.handle('btn_sign_in')
	assert a.state.status_kind == .error
	a.apply_fields({
		'account_client_id': ' voodoo '
	})
	a.handle('btn_sign_in')
	job := a.take_sign_in() or { panic('connexion attendue') }
	assert job.client_id == 'voodoo'
	assert job.provider == .google
	assert a.take_sign_in() == none, 'une seule à la fois'

	// Un échec rend la main sur les réglages.
	a.finish_sign_in(job.number, 'refusé')
	assert a.state.status_message == 'Connexion impossible : refusé'
	assert !a.state.wants_sign_in()

	// La fois suivante, la connexion commence aussitôt.
	a.handle('btn_cancel_account')
	a.handle('sign_in_google')
	second := a.take_sign_in() or { panic('connexion attendue') }
	a.handle('btn_cancel_account')
	assert !a.state.expects_sign_in(second.number)
	a.handle('sign_in_google')
	assert !a.state.expects_sign_in(second.number), 'une connexion annulée ne revient pas'
	a.state.set_status('')
	a.finish_sign_in(second.number, 'connexion annulée')
	assert a.state.status_message == ''
	assert a.state.wants_sign_in(), 'la nouvelle connexion attend son tour'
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
		username:   'moi@gmail.com'
		uses_token: true
	}
	a.save_account(domain.Account{
		id:            'acc'
		email_address: 'moi@gmail.com'
		provider:      .google
		incoming:      server
		outgoing:      server
	})!
	saved := a.state.accounts[0]
	assert saved.provider == .google
	assert saved.incoming.uses_token && saved.outgoing.uses_token

	assert a.state.signed_in_account(SignInJob{}, 'Moi@gmail.com', 'Moi@gmail.com')!.id == 'acc'
	assert a.state.signed_in_account(SignInJob{}, 'autre@gmail.com', 'autre@gmail.com')!.id == ''
	again := SignInJob{
		account_id: 'acc'
	}
	assert a.state.signed_in_account(again, 'moi@gmail.com', 'moi@gmail.com')!.id == 'acc'
	if _ := a.state.signed_in_account(again, 'autre@gmail.com', 'autre@gmail.com') {
		assert false, 'un autre compte ne doit pas remplacer celui-ci'
	}

	// Seul le nom d'un tel compte se modifie.
	a.handle('edit_account_acc')
	a.apply_fields({
		'account_name': 'Perso'
	})
	changed := a.state.account_form.apply(saved)!
	assert changed.name == 'Perso'
	assert changed.incoming == saved.incoming
}

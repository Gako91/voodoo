module app

import domain
import i18n

// SignIn follows the sign-in of an account in the browser.
pub struct SignIn {
pub mut:
	provider   domain.OAuthProvider
	account_id string // account to reconnect, empty for a new one
	login_hint string
	client_id  string // Voodoo's identifier at the provider
	is_waiting bool   // the provider's page is open, or about to be
}

// SignInJob is a sign-in to carry out; `number` tells it apart from a more recent one.
pub struct SignInJob {
pub:
	number     int
	provider   domain.OAuthProvider
	account_id string
	login_hint string
	client_id  string
}

pub fn (s AppState) wants_sign_in() bool {
	sign_in := s.sign_in or { return false }
	return sign_in.is_waiting && !s.is_signing_in
}

fn client_setting(provider domain.OAuthProvider) string {
	return 'oauth_client_${provider}'
}

// open_sign_in starts at once if Voodoo is already registered with the provider.
fn (mut a App) open_sign_in(provider domain.OAuthProvider, account domain.Account) ! {
	client_id := a.db.get_setting(client_setting(provider))!
	a.state.set_view(.settings)
	a.close_account_form()
	a.state.adding_account = true
	a.state.sign_in = SignIn{
		provider:   provider
		account_id: account.id
		login_hint: account.outgoing.username
		client_id:  client_id
		is_waiting: client_id != ''
	}
	a.state.sign_in_number++
}

// start_sign_in stores the identifier typed and asks to open the browser.
fn (mut a App) start_sign_in() ! {
	mut sign_in := a.state.sign_in or { return }
	sign_in.client_id = sign_in.client_id.trim_space()
	if sign_in.client_id == '' {
		return error(i18n.tr('Enter the client ID'))
	}
	a.db.set_setting(client_setting(sign_in.provider), sign_in.client_id)!
	sign_in.is_waiting = true
	a.state.sign_in = sign_in
	a.state.sign_in_number++
}

pub fn (mut a App) take_sign_in() ?SignInJob {
	if !a.state.wants_sign_in() {
		return none
	}
	sign_in := a.state.sign_in or { return none }
	a.state.is_signing_in = true
	return SignInJob{
		number:     a.state.sign_in_number
		provider:   sign_in.provider
		account_id: sign_in.account_id
		login_hint: sign_in.login_hint
		client_id:  sign_in.client_id
	}
}

// expects_sign_in tells whether this sign-in is still wanted.
pub fn (s AppState) expects_sign_in(number int) bool {
	sign_in := s.sign_in or { return false }
	return sign_in.is_waiting && s.sign_in_number == number
}

// signed_in_account finds the account this sign-in is about: the one to reconnect,
// or a password account with the same address. Without an id, it is to be created.
pub fn (s AppState) signed_in_account(job SignInJob, email string, username string) !domain.Account {
	if job.account_id != '' {
		account := s.account(job.account_id) or {
			return error(i18n.tr('this account no longer exists'))
		}
		if account.outgoing.username.to_lower() != username.to_lower() {
			return error(i18n.tr('you chose {0}, not {1}', email, account.email_address))
		}
		return account
	}
	for account in s.accounts {
		if account.email_address.to_lower() == email.to_lower() {
			return account
		}
	}
	return domain.Account{}
}

// finish_sign_in closes the job; after a failure, the settings remain to be fixed.
pub fn (mut a App) finish_sign_in(number int, failure string) {
	a.state.is_signing_in = false
	if failure == '' || !a.state.expects_sign_in(number) {
		return
	}
	if mut sign_in := a.state.sign_in {
		sign_in.is_waiting = false
		a.state.sign_in = sign_in
	}
	a.state.set_error(i18n.tr('Sign-in failed: {0}', failure))
}

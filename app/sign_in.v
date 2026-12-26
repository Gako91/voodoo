module app

import domain

// SignIn suit la connexion d'un compte dans le navigateur.
pub struct SignIn {
pub mut:
	provider   domain.OAuthProvider
	account_id string // compte à reconnecter, vide pour un nouveau
	login_hint string
	client_id  string // identifiant de Voodoo chez le fournisseur
	is_waiting bool   // la page du fournisseur est ouverte, ou va l'être
}

// SignInJob est une connexion à mener ; `number` la distingue d'une plus récente.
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

// open_sign_in commence aussitôt si Voodoo est déjà déclaré chez le fournisseur.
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

// start_sign_in retient l'identifiant saisi et demande l'ouverture du navigateur.
fn (mut a App) start_sign_in() ! {
	mut sign_in := a.state.sign_in or { return }
	sign_in.client_id = sign_in.client_id.trim_space()
	if sign_in.client_id == '' {
		return error('Indiquez l’identifiant client')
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

// expects_sign_in dit si cette connexion est toujours voulue.
pub fn (s AppState) expects_sign_in(number int) bool {
	sign_in := s.sign_in or { return false }
	return sign_in.is_waiting && s.sign_in_number == number
}

// signed_in_account trouve le compte que cette connexion concerne : celui à
// reconnecter, ou un compte à mot de passe de même adresse. Sans identifiant, il est à créer.
pub fn (s AppState) signed_in_account(job SignInJob, email string, username string) !domain.Account {
	if job.account_id != '' {
		account := s.account(job.account_id) or { return error('ce compte n’existe plus') }
		if account.outgoing.username.to_lower() != username.to_lower() {
			return error('vous avez choisi ${email}, pas ${account.email_address}')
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

// finish_sign_in clôt la tâche ; après un échec, les réglages restent à corriger.
pub fn (mut a App) finish_sign_in(number int, failure string) {
	a.state.is_signing_in = false
	if failure == '' || !a.state.expects_sign_in(number) {
		return
	}
	if mut sign_in := a.state.sign_in {
		sign_in.is_waiting = false
		a.state.sign_in = sign_in
	}
	a.state.set_error('Connexion impossible : ${failure}')
}

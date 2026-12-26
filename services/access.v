module services

import domain
import protocols.oauth
import protocols.wire
import security
import sync
import time

// Un jeton n'est plus utilisé peu avant sa fin, le temps d'une connexion.
const token_margin = 2 * time.minute

// Access donne le secret qui ouvre les serveurs d'un compte : son mot de passe,
// ou un jeton OAuth2 renouvelé à temps. Les jetons d'accès restent en mémoire.
@[heap]
pub struct Access {
	credentials security.CredentialStore
	provider_of fn (domain.OAuthProvider) !oauth.Provider = oauth.provider
mut:
	mu       &sync.Mutex = sync.new_mutex()
	renewing &sync.Mutex = sync.new_mutex()
	tokens   map[string]oauth.Token
}

pub fn new_access(credentials security.CredentialStore) &Access {
	return &Access{
		credentials: credentials
	}
}

// secret peut attendre le trousseau ou le réseau : jamais sous un verrou.
pub fn (mut a Access) secret(account domain.Account) !string {
	key := security.account_key(account.id)
	if account.provider == .none {
		return a.credentials.get(key)!
	}
	if token := a.valid_token(account.id) {
		return token
	}
	// Une seule demande, même si plusieurs tâches attendent le même jeton.
	a.renewing.lock()
	defer {
		a.renewing.unlock()
	}
	if token := a.valid_token(account.id) {
		return token
	}
	saved := a.credentials.get(key)!
	grant := oauth.decode_grant(saved)!
	provider := a.provider_of(account.provider)!
	token := provider.renew(grant)!
	if token.refresh_token !in ['', grant.refresh_token] {
		// Le compte a pu être supprimé ou reconnecté pendant la demande.
		if a.credentials.get(key) or { '' } == saved {
			renewed := oauth.Grant{
				...grant
				refresh_token: token.refresh_token
			}
			a.credentials.set(key, renewed.encode())!
		}
	}
	a.keep(account.id, token)
	return token.access_token
}

fn (mut a Access) valid_token(account_id string) ?string {
	a.mu.lock()
	defer {
		a.mu.unlock()
	}
	token := a.tokens[account_id] or { return none }
	if time.now().add(token_margin) >= token.expires_at {
		return none
	}
	return token.access_token
}

// keep retient un jeton tout juste obtenu.
pub fn (mut a Access) keep(account_id string, token oauth.Token) {
	a.mu.lock()
	a.tokens[account_id] = token
	a.mu.unlock()
}

pub fn (mut a Access) forget(account_id string) {
	a.mu.lock()
	a.tokens.delete(account_id)
	a.mu.unlock()
}

// check oublie un jeton que le serveur refuse : le prochain essai en prendra un neuf.
fn (mut a Access) check(account domain.Account, failure IError) {
	if failure is wire.TokenRefused {
		a.forget(account.id)
	}
}

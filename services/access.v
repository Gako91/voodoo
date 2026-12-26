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
	if account.provider == .none {
		return a.credentials.get(security.account_key(account.id))!
	}
	return a.token(account, account.id, oauth.Provider.renew)!
}

// graph_token ouvre les agendas et les contacts d'un compte Microsoft.
pub fn (mut a Access) graph_token(account domain.Account) !string {
	return a.token(account, graph_key(account.id), oauth.Provider.renew_graph)!
}

fn graph_key(account_id string) string {
	return '${account_id}|graph'
}

// token renvoie le jeton rangé sous `slot`, renouvelé au besoin.
fn (mut a Access) token(account domain.Account, slot string, renew fn (oauth.Provider, oauth.Grant) !oauth.Token) !string {
	key := security.account_key(account.id)
	if token := a.valid_token(slot) {
		return token
	}
	// Une seule demande, même si plusieurs tâches attendent le même jeton.
	a.renewing.lock()
	defer {
		a.renewing.unlock()
	}
	if token := a.valid_token(slot) {
		return token
	}
	saved := a.credentials.get(key)!
	grant := oauth.decode_grant(saved)!
	provider := a.provider_of(account.provider)!
	token := renew(provider, grant)!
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
	a.keep(slot, token)
	return token.access_token
}

fn (mut a Access) valid_token(slot string) ?string {
	a.mu.lock()
	defer {
		a.mu.unlock()
	}
	token := a.tokens[slot] or { return none }
	if time.now().add(token_margin) >= token.expires_at {
		return none
	}
	return token.access_token
}

// keep_session retient les jetons tout juste obtenus.
pub fn (mut a Access) keep_session(account_id string, session oauth.Session) {
	a.forget(account_id)
	a.keep(account_id, session.token)
	if session.reads_calendars && session.graph_token.access_token != '' {
		a.keep(graph_key(account_id), session.graph_token)
	}
}

fn (mut a Access) keep(slot string, token oauth.Token) {
	a.mu.lock()
	a.tokens[slot] = token
	a.mu.unlock()
}

pub fn (mut a Access) forget(account_id string) {
	a.mu.lock()
	a.tokens.delete(account_id)
	a.tokens.delete(graph_key(account_id))
	a.mu.unlock()
}

// check oublie un jeton que le serveur refuse : le prochain essai en prendra un neuf.
fn (mut a Access) check(account domain.Account, failure IError) {
	if failure is wire.TokenRefused {
		a.forget(account.id)
	}
}

module services

import domain
import protocols.oauth
import protocols.wire
import security
import sync
import time

// A token is no longer used shortly before it expires, to leave time to connect.
const token_margin = 2 * time.minute

// Access gives the secret that opens an account's servers: its password, or an
// OAuth2 token renewed in time. Access tokens stay in memory.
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

// secret may wait for the keyring or the network: never call it under a lock.
pub fn (mut a Access) secret(account domain.Account) !string {
	if account.provider == .none {
		return a.credentials.get(security.account_key(account.id))!
	}
	return a.token(account, account.id, oauth.Provider.renew)!
}

// graph_token opens the calendars and contacts of a Microsoft account.
pub fn (mut a Access) graph_token(account domain.Account) !string {
	return a.token(account, graph_key(account.id), oauth.Provider.renew_graph)!
}

fn graph_key(account_id string) string {
	return '${account_id}|graph'
}

// token returns the token stored under `slot`, renewed if needed.
fn (mut a Access) token(account domain.Account, slot string, renew fn (oauth.Provider, oauth.Grant) !oauth.Token) !string {
	key := security.account_key(account.id)
	if token := a.valid_token(slot) {
		return token
	}
	// A single request, even if several tasks wait for the same token.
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
		// The account may have been deleted or signed in again during the request.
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

// keep_session remembers the tokens just obtained.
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

// check forgets a token the server refuses: the next attempt will get a new one.
fn (mut a Access) check(account domain.Account, failure IError) {
	if failure is wire.TokenRefused {
		a.forget(account.id)
	}
}

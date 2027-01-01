module security

import i18n
import vulpi.webview

const app_id = 'voodoo'

// CredentialStore keeps passwords out of the database.
pub interface CredentialStore {
	set(key string, secret string) !
	get(key string) !string
	delete(key string) !
}

// SystemCredentials uses the system keyring (libsecret on Linux).
pub struct SystemCredentials {
	vault webview.CredentialStore = webview.CredentialStore{
		app_id: app_id
	}
}

pub fn (s SystemCredentials) set(key string, secret string) ! {
	s.vault.set(key, secret)!
}

pub fn (s SystemCredentials) get(key string) !string {
	value := s.vault.get(key)!
	if !value.found {
		return error(i18n.tr('Password missing from the keyring'))
	}
	return value.value
}

pub fn (s SystemCredentials) delete(key string) ! {
	s.vault.delete(key)!
}

// client_key names the client secret of the app registered with a provider.
pub fn client_key(provider string) string {
	return 'oauth-${provider}'
}

// account_key names the account's keyring entry, shared by sending and receiving.
// The prefix is historical: changing it would lose the passwords.
pub fn account_key(account_id string) string {
	return 'smtp-${account_id}'
}

module security

import vulpi.webview

const app_id = 'voodoo'

// CredentialStore garde les mots de passe hors de la base de données.
pub interface CredentialStore {
	set(key string, secret string) !
	get(key string) !string
	delete(key string) !
}

// SystemCredentials utilise le trousseau du système (libsecret sous Linux).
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
		return error('Mot de passe absent du trousseau')
	}
	return value.value
}

pub fn (s SystemCredentials) delete(key string) ! {
	s.vault.delete(key)!
}

// client_key nomme le code secret de l'application déclarée chez un fournisseur.
pub fn client_key(provider string) string {
	return 'oauth-${provider}'
}

// account_key nomme l'entrée du trousseau du compte, commune à l'envoi et à la
// réception. Le préfixe est historique : le changer perdrait les mots de passe.
pub fn account_key(account_id string) string {
	return 'smtp-${account_id}'
}

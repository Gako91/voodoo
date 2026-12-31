module domain

import time

pub enum AccountType {
	imap_smtp
	pop3_smtp
	exchange
	caldav_carddav
}

pub enum SecurityType {
	none
	ssl_tls
	starttls
}

// OAuthProvider désigne le service qui connecte le compte sans mot de passe.
pub enum OAuthProvider {
	none
	google
	microsoft
}

pub fn (p OAuthProvider) label() string {
	return match p {
		.none { '' }
		.google { 'Google' }
		.microsoft { 'Microsoft' }
	}
}

pub struct ServerConfig {
pub mut:
	host     string
	port     int
	security SecurityType
	username string
	// Le secret transmis est un jeton OAuth2, pas un mot de passe.
	uses_token bool
}

// same_mailbox indique si les deux configurations désignent la même boîte ; le
// port et le chiffrement n'y changent rien.
pub fn (c ServerConfig) same_mailbox(other ServerConfig) bool {
	return c.host == other.host && c.username == other.username
}

pub struct Account {
pub mut:
	id            string
	name          string
	email_address string
	account_type  AccountType
	provider      OAuthProvider // none : connexion par mot de passe
	incoming      ServerConfig
	outgoing      ServerConfig
	caldav_url    string // vide : pas d'agenda en ligne ; pour Microsoft, adresse de Graph
	carddav_url   string // vide : pas de contacts CardDAV
	signature     string // texte ajouté aux messages, vide : aucune
	is_active     bool
	created_at    time.Time
	updated_at    time.Time
}

// online_place nomme l'endroit où sont ses agendas et ses contacts, dans une phrase.
pub fn (a Account) online_place() string {
	return if a.uses_graph() { 'chez Outlook' } else { 'sur le serveur' }
}

// contacts_url est l'adresse où sont lus ses contacts, vide s'il n'en a pas.
pub fn (a Account) contacts_url() string {
	return if a.uses_graph() { a.caldav_url } else { a.carddav_url }
}

// uses_graph indique un compte dont les agendas et les contacts viennent d'Outlook.
pub fn (a Account) uses_graph() bool {
	return a.provider == .microsoft && a.caldav_url != ''
}

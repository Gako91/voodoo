module domain

import i18n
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

// OAuthProvider is the service that signs the account in without a password.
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
	// The secret sent is an OAuth2 token, not a password.
	uses_token bool
}

// same_mailbox tells whether both configurations point to the same mailbox; the
// port and the encryption make no difference.
pub fn (c ServerConfig) same_mailbox(other ServerConfig) bool {
	return c.host == other.host && c.username == other.username
}

pub struct Account {
pub mut:
	id            string
	name          string
	email_address string
	account_type  AccountType
	provider      OAuthProvider // none: password sign-in
	incoming      ServerConfig
	outgoing      ServerConfig
	caldav_url    string // empty: no online calendar; for Microsoft, the Graph address
	carddav_url   string // empty: no CardDAV contacts
	signature     string // text added to messages, empty: none
	is_active     bool
	created_at    time.Time
	updated_at    time.Time
}

// online_place names where its calendars and contacts are, within a sentence.
pub fn (a Account) online_place() string {
	return if a.uses_graph() { i18n.tr('in Outlook') } else { i18n.tr('on the server') }
}

// contacts_url is the address its contacts are read from, empty if it has none.
pub fn (a Account) contacts_url() string {
	return if a.uses_graph() { a.caldav_url } else { a.carddav_url }
}

// uses_graph tells whether the account's calendars and contacts come from Outlook.
pub fn (a Account) uses_graph() bool {
	return a.provider == .microsoft && a.caldav_url != ''
}

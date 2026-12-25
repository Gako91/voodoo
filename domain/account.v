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

pub struct ServerConfig {
pub mut:
	host          string
	port          int
	security      SecurityType
	username      string
	auth_type     string
	refresh_token string
}

pub struct Account {
pub mut:
	id            string
	name          string
	email_address string
	account_type  AccountType
	incoming      ServerConfig
	outgoing      ServerConfig
	is_active     bool
	created_at    time.Time
	updated_at    time.Time
}

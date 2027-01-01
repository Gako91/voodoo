module domain

import i18n
import net.mail
import net.urllib
import time

// AddressTexts holds the messages about a server address the user typed.
struct AddressTexts {
	invalid   string
	has_login string
	not_https string
}

const calendar_address_texts = AddressTexts{
	invalid:   i18n.mark('The calendar address is invalid')
	has_login: i18n.mark('Remove the username and password from the calendar address')
	not_https: i18n.mark('The calendar address must start with https://')
}

const contacts_address_texts = AddressTexts{
	invalid:   i18n.mark('The contacts address is invalid')
	has_login: i18n.mark('Remove the username and password from the contacts address')
	not_https: i18n.mark('The contacts address must start with https://')
}

// AccountForm holds what was typed for an account; `id` is empty on creation.
// The password is not part of it: it goes straight to the keyring.
pub struct AccountForm {
pub mut:
	id            string
	provider      OAuthProvider
	name          string
	email         string
	username      string
	host          string
	port          string = '465'
	security      string = 'ssl_tls'
	imap_host     string
	imap_port     string = '993'
	imap_security string = 'ssl_tls'
	caldav_url    string
	carddav_url   string
	signature     string
}

pub fn new_account_form(a Account) AccountForm {
	mut form := AccountForm{
		id:          a.id
		provider:    a.provider
		name:        a.name
		email:       a.email_address
		username:    if a.outgoing.username == a.email_address { '' } else { a.outgoing.username }
		host:        a.outgoing.host
		port:        a.outgoing.port.str()
		security:    a.outgoing.security.str()
		caldav_url:  a.caldav_url
		carddav_url: a.carddav_url
		signature:   a.signature
	}
	if a.incoming.host != '' {
		form.imap_host = a.incoming.host
		form.imap_port = a.incoming.port.str()
		form.imap_security = a.incoming.security.str()
	}
	return form
}

// apply validates the input and updates the `base` account.
pub fn (f AccountForm) apply(base Account) !Account {
	if base.provider != .none {
		// The rest comes from the provider.
		return Account{
			...base
			name:       f.name.trim_space()
			signature:  tidy_signature(f.signature)
			updated_at: time.now()
		}
	}
	address := mail.parse_address(f.email) or { return error(i18n.tr('Invalid email address')) }
	username := if f.username.trim_space() == '' {
		address.address
	} else {
		f.username.trim_space()
	}
	return Account{
		...base
		name:          f.name.trim_space()
		email_address: address.address
		account_type:  .imap_smtp
		incoming:      if f.imap_host.trim_space() == '' {
			ServerConfig{}
		} else {
			server('IMAP', f.imap_host, f.imap_port, f.imap_security, username)!
		}
		outgoing:      server('SMTP', f.host, f.port, f.security, username)!
		caldav_url:    server_address(f.caldav_url, calendar_address_texts)!
		carddav_url:   server_address(f.carddav_url, contacts_address_texts)!
		signature:     tidy_signature(f.signature)
		is_active:     true
		updated_at:    time.now()
	}
}

fn server_address(raw string, texts AddressTexts) !string {
	text := raw.trim_space()
	if text == '' {
		return ''
	}
	url := if text.contains('://') { text } else { 'https://${text}' }
	check_server_url(url, texts)!
	return url
}

// check_caldav_url only accepts an encrypted address, except on this computer:
// the password goes with every request.
pub fn check_caldav_url(raw string) ! {
	check_server_url(raw, calendar_address_texts)!
}

fn check_server_url(raw string, texts AddressTexts) ! {
	url := urllib.parse(raw) or { return error(i18n.tr(texts.invalid)) }
	if url.hostname() == '' {
		return error(i18n.tr(texts.invalid))
	}
	if user := url.user {
		if user.username != '' || user.password != '' {
			return error(i18n.tr(texts.has_login))
		}
	}
	if url.scheme != 'https'
		&& !(url.scheme == 'http' && url.hostname() in ['localhost', '127.0.0.1', '::1']) {
		return error(i18n.tr(texts.not_https))
	}
}

fn server(kind string, raw_host string, raw_port string, raw_security string, username string) !ServerConfig {
	host := raw_host.trim_space()
	if host == '' || host.contains_any(' /:\t\r\n') {
		return error(i18n.tr('Invalid {0} server', kind))
	}
	port := raw_port.trim_space().int()
	if port < 1 || port > 65535 {
		return error(i18n.tr('Invalid {0} port', kind))
	}
	security := match raw_security {
		'ssl_tls' { SecurityType.ssl_tls }
		'starttls' { SecurityType.starttls }
		else { return error(i18n.tr('Invalid connection security')) }
	}
	return ServerConfig{
		host:     host
		port:     port
		security: security
		username: username
	}
}

module domain

import net.mail
import time

// AccountForm contient la saisie d'un compte ; `id` est vide à la création.
// Le mot de passe n'y figure pas : il passe directement au trousseau.
pub struct AccountForm {
pub mut:
	id            string
	name          string
	email         string
	username      string
	host          string
	port          string = '465'
	security      string = 'ssl_tls'
	imap_host     string
	imap_port     string = '993'
	imap_security string = 'ssl_tls'
}

pub fn new_account_form(a Account) AccountForm {
	mut form := AccountForm{
		id:       a.id
		name:     a.name
		email:    a.email_address
		username: if a.outgoing.username == a.email_address { '' } else { a.outgoing.username }
		host:     a.outgoing.host
		port:     a.outgoing.port.str()
		security: a.outgoing.security.str()
	}
	if a.incoming.host != '' {
		form.imap_host = a.incoming.host
		form.imap_port = a.incoming.port.str()
		form.imap_security = a.incoming.security.str()
	}
	return form
}

// apply valide la saisie et met à jour le compte `base`.
pub fn (f AccountForm) apply(base Account) !Account {
	address := mail.parse_address(f.email) or { return error('Adresse e-mail invalide') }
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
		is_active:     true
		updated_at:    time.now()
	}
}

fn server(kind string, raw_host string, raw_port string, raw_security string, username string) !ServerConfig {
	host := raw_host.trim_space()
	if host == '' || host.contains_any(' /:\t\r\n') {
		return error('Serveur ${kind} invalide')
	}
	port := raw_port.trim_space().int()
	if port < 1 || port > 65535 {
		return error('Port ${kind} invalide')
	}
	security := match raw_security {
		'ssl_tls' { SecurityType.ssl_tls }
		'starttls' { SecurityType.starttls }
		else { return error('Sécurité de connexion invalide') }
	}
	return ServerConfig{
		host:     host
		port:     port
		security: security
		username: username
	}
}

module domain

import net.mail
import net.urllib
import time

// AccountForm contient la saisie d'un compte ; `id` est vide à la création.
// Le mot de passe n'y figure pas : il passe directement au trousseau.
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

// apply valide la saisie et met à jour le compte `base`.
pub fn (f AccountForm) apply(base Account) !Account {
	if base.provider != .none {
		// Le reste vient du fournisseur.
		return Account{
			...base
			name:       f.name.trim_space()
			signature:  tidy_signature(f.signature)
			updated_at: time.now()
		}
	}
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
		caldav_url:    server_address(f.caldav_url, "de l'agenda")!
		carddav_url:   server_address(f.carddav_url, 'des contacts')!
		signature:     tidy_signature(f.signature)
		is_active:     true
		updated_at:    time.now()
	}
}

fn server_address(raw string, whose string) !string {
	text := raw.trim_space()
	if text == '' {
		return ''
	}
	url := if text.contains('://') { text } else { 'https://${text}' }
	check_server_url(url, whose)!
	return url
}

// check_caldav_url n'accepte qu'une adresse chiffrée, sauf sur cet ordinateur :
// le mot de passe accompagne chaque requête.
pub fn check_caldav_url(raw string) ! {
	check_server_url(raw, "de l'agenda")!
}

fn check_server_url(raw string, whose string) ! {
	url := urllib.parse(raw) or { return error("L'adresse ${whose} est invalide") }
	if url.hostname() == '' {
		return error("L'adresse ${whose} est invalide")
	}
	if user := url.user {
		if user.username != '' || user.password != '' {
			return error("Retirez l'identifiant et le mot de passe de l'adresse ${whose}")
		}
	}
	if url.scheme != 'https'
		&& !(url.scheme == 'http' && url.hostname() in ['localhost', '127.0.0.1', '::1']) {
		return error("L'adresse ${whose} doit commencer par https://")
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

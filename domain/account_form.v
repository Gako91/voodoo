module domain

import net.mail
import time

// AccountForm contient la saisie d'un nouveau compte. Le mot de passe n'y
// figure pas : il passe directement au trousseau du système.
pub struct AccountForm {
pub mut:
	name     string
	email    string
	host     string
	port     string = '465'
	security string = 'ssl_tls'
	username string
}

// to_account valide la saisie et construit le compte d'identifiant `id`.
pub fn (f AccountForm) to_account(id string) !Account {
	address := mail.parse_address(f.email) or { return error('Adresse e-mail invalide') }
	host := f.host.trim_space()
	if host == '' || host.contains_any(' /:\t\r\n') {
		return error('Serveur SMTP invalide')
	}
	port := f.port.trim_space().int()
	if port < 1 || port > 65535 {
		return error('Port SMTP invalide')
	}
	security := match f.security {
		'ssl_tls' { SecurityType.ssl_tls }
		'starttls' { SecurityType.starttls }
		else { return error('Sécurité de connexion invalide') }
	}
	username := f.username.trim_space()
	now := time.now()
	return Account{
		id:            id
		name:          f.name.trim_space()
		email_address: address.address
		account_type:  .imap_smtp
		outgoing:      ServerConfig{
			host:     host
			port:     port
			security: security
			username: if username == '' { address.address } else { username }
		}
		is_active:     true
		created_at:    now
		updated_at:    now
	}
}

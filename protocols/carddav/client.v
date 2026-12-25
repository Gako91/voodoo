module carddav

import net.http
import domain

pub struct CardDavClient {
pub mut:
	config domain.ServerConfig
}

pub fn new_carddav_client(config domain.ServerConfig) CardDavClient {
	return CardDavClient{
		config: config
	}
}

pub fn (mut c CardDavClient) fetch_contacts(password string) ![]domain.Contact {
	mut contacts := []domain.Contact{}
	// Requete PROPFIND WebDAV / CardDAV
	req := http.Request{
		method: .propfind
		url:    'https://${c.config.host}:${c.config.port}/dav/addressbooks/'
	}
	_ := req.do() or {
		return contacts
	}
	return contacts
}

pub fn (mut c CardDavClient) create_contact(addressbook_url string, contact domain.Contact) ! {
	// Requete PUT avec format vCard (.vcf)
}

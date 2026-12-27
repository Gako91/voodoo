module caldav

import domain
import protocols.ical

// Nombre de fiches demandées à la fois : elles contiennent souvent une photo.
const cards_per_request = 50

// new_carddav_client lit des carnets d'adresses (RFC 6352).
pub fn new_carddav_client(url string, username string, password string) CalDavClient {
	return CalDavClient{
		...new_caldav_client(url, username, password)
		service: contact_service
	}
}

// fetch_address_books liste les carnets de l'utilisateur.
pub fn (c CalDavClient) fetch_address_books(account_id string) ![]domain.AddressBook {
	answer := c.query(.propfind, c.find_home()!, 1,
		'<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:displayname/><S:getctag/><D:sync-token/></D:prop></D:propfind>')!
	mut books := []domain.AddressBook{}
	for resource in answer.resources {
		if descend(resource.props, 'resourcetype', 'addressbook') == none {
			continue
		}
		url := resolve(answer.url, resource.href)!
		name := text_at(resource.props, 'displayname')
		books << domain.AddressBook{
			id:         '${account_id}|${url}'
			account_id: account_id
			name:       if name == '' { url.trim_right('/').all_after_last('/') } else { name }
			version:    version_of(resource)
		}
	}
	return books
}

// fetch_contacts lit toutes les fiches d'un carnet.
pub fn (c CalDavClient) fetch_contacts(book domain.AddressBook) ![]domain.Contact {
	url := domain.remote_id(book.id)
	list := c.query(.propfind, url, 1,
		'<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:getetag/></D:prop></D:propfind>')!
	// Le carnet lui-même figure dans la réponse.
	paths := list.resources.filter(descend(it.props, 'resourcetype', 'collection') == none
		&& descend(it.props, 'getetag') != none).map(path_of(it.href))
	mut contacts := []domain.Contact{cap: paths.len}
	mut received := 0
	for start := 0; start < paths.len; start += cards_per_request {
		end := if start + cards_per_request < paths.len {
			start + cards_per_request
		} else {
			paths.len
		}
		wanted := paths[start..end].map('<D:href>${escape(it)}</D:href>').join('')
		answer := c.query(.report, url, 0, '<V:addressbook-multiget ${namespaces}><D:prop><D:getetag/><V:address-data/></D:prop>${wanted}</V:addressbook-multiget>')!
		for resource in answer.resources {
			data := descend(resource.props, 'address-data') or { continue }
			received++
			contact := ical.read_contact(text(data)) or { continue }
			contacts << domain.Contact{
				...contact
				id:         '${book.account_id}|${resolve(answer.url, resource.href)!}'
				account_id: book.account_id
				book_id:    book.id
			}
		}
	}
	if received == 0 && paths.len > 0 {
		// Sans cette erreur, la copie locale serait vidée.
		return error('le serveur n’a renvoyé aucune fiche')
	}
	return contacts
}

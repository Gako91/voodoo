module caldav

import domain
import i18n
import protocols.ical
import time

// Number of cards requested at a time: they often contain a photo.
const cards_per_request = 50

// new_carddav_client reads and edits address books (RFC 6352).
pub fn new_carddav_client(url string, username string, password string) CalDavClient {
	return CalDavClient{
		...new_caldav_client(url, username, password)
		service: contact_service
	}
}

// fetch_address_books lists the user's address books.
pub fn (c CalDavClient) fetch_address_books(account_id string) ![]domain.AddressBook {
	answer := c.query(.propfind, c.find_home()!, 1,
		'<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:displayname/><S:getctag/><D:sync-token/><D:current-user-privilege-set/></D:prop></D:propfind>')!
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
			can_edit:   can_write(resource)
		}
	}
	return books
}

// fetch_contacts reads every card of an address book.
pub fn (c CalDavClient) fetch_contacts(book domain.AddressBook) ![]domain.Contact {
	url := domain.remote_id(book.id)
	list := c.query(.propfind, url, 1,
		'<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:getetag/></D:prop></D:propfind>')!
	// The address book itself is part of the answer.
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
		answer := c.query(.report, url, c.service.depth, '<${c.service.multiget} ${namespaces}><D:prop><D:getetag/><${c.service.data}/></D:prop>${wanted}</${c.service.multiget}>')!
		for resource in answer.resources {
			data := descend(resource.props, 'address-data') or { continue }
			received++
			contact := ical.read_contact(text(data)) or { continue }
			contacts << domain.Contact{
				...contact
				id:         '${book.account_id}|${resolve(answer.url, resource.href)!}'
				account_id: book.account_id
				book_id:    book.id
				etag:       text_at(resource.props, 'getetag')
			}
		}
	}
	if received == 0 && paths.len > 0 {
		// Without this error, the local copy would be emptied.
		return error(i18n.tr('the server returned no contacts'))
	}
	return contacts
}

// save_contact creates the card, or only writes the changes to it. Nothing is sent
// if it has changed since it was last read.
pub fn (c CalDavClient) save_contact(before domain.Contact, contact domain.Contact) !domain.Contact {
	book := domain.remote_id(contact.book_id)
	if before.id == '' {
		url := resolve(book.trim_right('/') + '/', '${contact.vcard_uid}.vcf')!
		card := ical.new_card(contact)
		etag := c.create_file(book, url, card)!
		return saved_contact(card, etag, domain.Contact{
			...contact
			id: '${contact.account_id}|${url}'
		})
	}
	file := c.read_file(book, domain.remote_id(before.id), before.etag)!
	card := ical.edit_card(file.text, before, contact)!
	if card == file.text {
		return saved_contact(card, file.etag, contact)
	}
	return saved_contact(card, c.put(file.url, card, file.condition())!, contact)
}

// saved_contact reads the sent card back: that is how it will be read next time.
fn saved_contact(card string, etag string, contact domain.Contact) domain.Contact {
	read := ical.read_contact(card) or { contact }
	return domain.Contact{
		...read
		id:         contact.id
		account_id: contact.account_id
		book_id:    contact.book_id
		etag:       etag
		created_at: contact.created_at
		updated_at: time.now()
	}
}

pub fn (c CalDavClient) delete_contact(contact domain.Contact) ! {
	file := c.read_file(domain.remote_id(contact.book_id), domain.remote_id(contact.id), contact.etag) or {
		if err is HttpError && err.status == 404 {
			return // already deleted elsewhere
		}
		return err
	}
	c.delete_file(file)!
}

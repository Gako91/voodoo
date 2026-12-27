module sync_engine

import domain
import protocols.caldav

// fetch_address_books lit les carnets CardDAV d'un compte sans toucher à la base.
// Un carnet en échec n'empêche pas les autres : sa copie locale est gardée.
pub fn fetch_address_books(request CalendarRequest, secret string, mut errors []string) !domain.BooksSnapshot {
	account := request.account
	client := caldav.new_carddav_client(account.carddav_url, account.outgoing.username, secret)
	books := client.fetch_address_books(account.id)!
	mut updates := []domain.BookUpdate{}
	for book in books {
		if book.version != ''
			&& request.known_books.any(it.id == book.id && it.version == book.version) {
			continue
		}
		contacts := client.fetch_contacts(book) or {
			errors << '${book.name} : ${err}'
			continue
		}
		updates << domain.BookUpdate{
			book:     book
			contacts: contacts
		}
	}
	return domain.BooksSnapshot{
		account_id: account.id
		source_url: account.carddav_url
		username:   account.outgoing.username
		books:      books
		updates:    updates
	}
}

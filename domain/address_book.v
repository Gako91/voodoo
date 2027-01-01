module domain

// AddressBook is an address book read from a CardDAV server.
pub struct AddressBook {
pub mut:
	id         string // account|address of the book
	account_id string
	name       string
	version    string // changes whenever the server modifies the book
	can_edit   bool   // Voodoo can write to it
}

// BookUpdate is the new content of an address book.
pub struct BookUpdate {
pub mut:
	book     AddressBook
	contacts []Contact
}

// BooksSnapshot gathers an account's address books and those that were read again.
pub struct BooksSnapshot {
pub:
	account_id string
	source_url string // address and username actually used
	username   string
	books      []AddressBook
	updates    []BookUpdate
}

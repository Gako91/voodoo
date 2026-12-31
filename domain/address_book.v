module domain

// AddressBook est un carnet d'adresses lu sur un serveur CardDAV.
pub struct AddressBook {
pub mut:
	id         string // compte|adresse du carnet
	account_id string
	name       string
	version    string // change dès que le serveur modifie le carnet
	can_edit   bool   // Voodoo peut y écrire
}

// BookUpdate est le nouveau contenu d'un carnet.
pub struct BookUpdate {
pub mut:
	book     AddressBook
	contacts []Contact
}

// BooksSnapshot réunit les carnets d'un compte et ceux qui ont été relus.
pub struct BooksSnapshot {
pub:
	account_id string
	source_url string // adresse et identifiant réellement utilisés
	username   string
	books      []AddressBook
	updates    []BookUpdate
}

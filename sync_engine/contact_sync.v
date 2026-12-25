module sync_engine

import domain
import storage
import protocols.carddav

pub struct ContactSyncEngine {
pub mut:
	repo storage.ContactRepository
}

pub fn new_contact_sync_engine(repo storage.ContactRepository) ContactSyncEngine {
	return ContactSyncEngine{
		repo: repo
	}
}

pub fn (mut e ContactSyncEngine) sync_account(account domain.Account, password string) ! {
	mut client := carddav.new_carddav_client(account.incoming)
	contacts := client.fetch_contacts(password)!
	for contact in contacts {
		e.repo.save_contact(contact)!
	}
}

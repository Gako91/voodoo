module sync_engine

import domain
import storage
import protocols.imap

pub struct MailSyncEngine {
pub mut:
	repo storage.MailRepository
}

pub fn new_mail_sync_engine(repo storage.MailRepository) MailSyncEngine {
	return MailSyncEngine{
		repo: repo
	}
}

pub fn (mut e MailSyncEngine) sync_account(account domain.Account, password string) ! {
	mut client := imap.new_imap_client(account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}

	folders := client.fetch_folders()!
	for folder in folders {
		emails := client.fetch_emails(folder.name, 50)!
		for email in emails {
			e.repo.save_email(email)!
		}
	}
}

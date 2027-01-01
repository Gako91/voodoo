module sync_engine

import domain
import protocols.imap

// Number of recent messages read in a folder not known yet; those the database
// already holds are still tracked beyond it.
const messages_per_folder = 50
// Number of messages added by "Load more".
const older_messages = 100

// MailRequest describes what to read for an account.
pub struct MailRequest {
pub:
	account domain.Account
	// folder_id is the folder on screen; the inbox is always read.
	folder_id string
	// load_older also asks for older messages in that folder.
	load_older bool
	known      map[string]domain.KnownMailbox
}

// fetch_mail reads the server without touching the database: the call is long and
// must not hold any lock.
pub fn fetch_mail(request MailRequest, mut client imap.ImapClient) !domain.AccountSnapshot {
	folders := client.fetch_folders(request.account.id)!
	mut updates := []domain.MailboxUpdate{}
	for folder in folders {
		if folder.folder_type == .inbox || folder.id == request.folder_id {
			older := if request.load_older && folder.id == request.folder_id {
				older_messages
			} else {
				0
			}
			updates << client.fetch_mailbox(folder, request.known[folder.id], messages_per_folder,
				older)!
		}
	}
	return domain.AccountSnapshot{
		account_id: request.account.id
		source:     request.account.incoming
		folders:    folders
		updates:    updates
	}
}

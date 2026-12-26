module sync_engine

import domain
import protocols.imap
import storage

// Nombre de messages récents lus dans un dossier encore inconnu ; ceux que la
// base contient déjà restent suivis au-delà.
const messages_per_folder = 50
// Nombre de messages ajoutés par « Charger plus ».
const older_messages = 100

// MailRequest décrit ce qu'il faut lire pour un compte.
pub struct MailRequest {
pub:
	account domain.Account
	// folder_id est le dossier affiché ; la réception est toujours lue.
	folder_id string
	// load_older demande aussi des messages plus anciens dans ce dossier.
	load_older bool
	known      map[string]domain.KnownMailbox
}

// fetch_mail lit le serveur sans toucher à la base : l'appel est long et ne
// doit retenir aucun verrou.
pub fn fetch_mail(request MailRequest, password string) !domain.AccountSnapshot {
	mut client := imap.new_imap_client(request.account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}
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

pub struct MailSyncEngine {
pub mut:
	repo storage.FolderRepository
}

pub fn new_mail_sync_engine(repo storage.FolderRepository) MailSyncEngine {
	return MailSyncEngine{
		repo: repo
	}
}

pub fn (mut e MailSyncEngine) sync_account(account domain.Account, password string) ! {
	e.repo.apply_snapshot(fetch_mail(MailRequest{ account: account }, password)!)!
}

module services

import domain
import protocols.imap
import protocols.smtp
import rand
import security
import storage
import sync_engine
import time

// Ces serveurs rangent eux-mêmes ce qu'ils envoient : une copie ferait doublon.
const self_filing_hosts = ['smtp.gmail.com', 'smtp.googlemail.com', 'smtp.office365.com',
	'smtp-mail.outlook.com']

const slowest_bytes_per_second = 64 * 1024

// Ces appels sont bloquants : ne pas les exécuter dans le thread de l'interface.

// SentMail est un message parti, tel qu'il a été transmis.
pub struct SentMail {
pub:
	email   domain.Email
	message []u8
}

// send_draft envoie le brouillon avec le mot de passe gardé au trousseau.
pub fn send_draft(account domain.Account, draft domain.Draft, credentials security.CredentialStore) !SentMail {
	email := domain.Email{
		...draft.to_email(account)!
		date:       time.now()
		message_id: '<${rand.uuid_v4()}@${account.email_address.all_after_last('@')}>'
	}
	// Le message est complet avant toute connexion.
	message := smtp.compose(email)!
	password := credentials.get(security.account_key(account.id))!
	mut client := smtp.new_smtp_client(account.outgoing)
	client.send(email, message, password)!
	return SentMail{
		email:   email
		message: message
	}
}

// save_sent_copy range un message parti dans le dossier « Envoyés » du compte.
pub fn save_sent_copy(account domain.Account, sent SentMail, credentials security.CredentialStore) ! {
	if account.incoming.host == '' || account.outgoing.host.to_lower() in self_filing_hosts {
		return
	}
	message := smtp.sent_copy(sent.email, sent.message)!
	password := credentials.get(security.account_key(account.id))!
	mut client := imap.new_imap_client(account.incoming)
	client.timeout = transfer_timeout(message.len)
	client.connect(password)!
	defer {
		client.disconnect()
	}
	client.save_sent(message)!
}

// transfer_timeout laisse le temps de transmettre `size` octets : net.imap
// applique son délai à l'écriture du message entier.
fn transfer_timeout(size int) time.Duration {
	return 30 * time.second + size / slowest_bytes_per_second * time.second
}

// receive_mail lit le courrier d'un compte, sans rien modifier sur le serveur.
pub fn receive_mail(request sync_engine.MailRequest, credentials security.CredentialStore) !domain.AccountSnapshot {
	password := credentials.get(security.account_key(request.account.id))!
	return sync_engine.fetch_mail(request, password)!
}

// read_html lit la mise en page d'un message, vide s'il n'en a pas.
pub fn read_html(request domain.HtmlRequest, credentials security.CredentialStore) !string {
	password := credentials.get(security.account_key(request.account.id))!
	mut client := imap.new_imap_client(request.account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}
	return client.fetch_html(request.folder, request.uid)!
}

// mark_read signale des lectures au serveur et renvoie celles qu'il a acceptées ;
// un dossier refusé n'empêche pas les autres.
pub fn mark_read(request domain.MarkRequest, credentials security.CredentialStore, mut errors []string) ![]domain.ReadMarks {
	password := credentials.get(security.account_key(request.account.id))!
	mut client := imap.new_imap_client(request.account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}
	mut sent := []domain.ReadMarks{}
	for marks in request.marks {
		client.mark_read(marks) or {
			errors << '${marks.folder.name} : ${describe(err)}'
			continue
		}
		sent << marks
	}
	return sent
}

// move_mail déplace ou efface des messages d'un même compte, et renvoie les
// identifiants de ceux que le serveur a traités.
pub fn move_mail(account domain.Account, requests []domain.MoveRequest, credentials security.CredentialStore, mut errors []string) ![]string {
	password := credentials.get(security.account_key(account.id))!
	mut client := imap.new_imap_client(account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}
	mut done := []string{}
	for request in requests {
		client.move_message(request) or {
			reason := describe(err)
			// La même panne touche souvent tout le lot.
			if reason !in errors {
				errors << reason
			}
			continue
		}
		done << request.email_id
	}
	return done
}

// describe donne un texte à toute erreur : certaines erreurs réseau de V n'en ont pas.
pub fn describe(err IError) string {
	message := err.msg().trim_space()
	return if message == '' { 'connexion interrompue' } else { message }
}

// download_attachment enregistre un fichier joint dans `dir` et renvoie son chemin.
pub fn download_attachment(request domain.AttachmentRequest, credentials security.CredentialStore, dir string) !string {
	password := credentials.get(security.account_key(request.account.id))!
	mut client := imap.new_imap_client(request.account.incoming)
	client.connect(password)!
	defer {
		client.disconnect()
	}
	mut download := storage.new_download(dir)!
	name := client.fetch_attachment(request.folder, request.uid, request.attachment, fn [mut download] (data []u8) ! {
		download.write(data)!
	}) or {
		download.discard()
		return err
	}
	return download.commit(name) or {
		download.discard()
		return err
	}
}

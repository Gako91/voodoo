module services

import domain
import protocols.imap
import protocols.smtp
import security
import storage
import sync_engine

// Ces appels sont bloquants : ne pas les exécuter dans le thread de l'interface.

// send_draft envoie le brouillon avec le mot de passe gardé au trousseau.
pub fn send_draft(account domain.Account, draft domain.Draft, credentials security.CredentialStore) ! {
	email := draft.to_email(account)!
	password := credentials.get(security.account_key(account.id))!
	mut client := smtp.new_smtp_client(account.outgoing)
	client.send(email, password)!
}

// receive_mail lit le courrier d'un compte, sans rien modifier sur le serveur.
pub fn receive_mail(request sync_engine.MailRequest, credentials security.CredentialStore) !domain.AccountSnapshot {
	password := credentials.get(security.account_key(request.account.id))!
	return sync_engine.fetch_mail(request, password)!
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

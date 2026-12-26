module services

import domain
import os
import protocols.imap
import protocols.smtp
import rand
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

// open_mailbox ouvre une session IMAP, à fermer par l'appelant.
fn open_mailbox(account domain.Account, timeout time.Duration, mut access Access) !imap.ImapClient {
	secret := access.secret(account)!
	mut client := imap.new_imap_client(account.incoming)
	client.timeout = timeout
	client.connect(secret) or {
		access.check(account, err)
		return err
	}
	return client
}

// send_draft envoie le brouillon avec les identifiants gardés au trousseau.
// `files` sont ses fichiers joints encore sur le serveur.
pub fn send_draft(account domain.Account, draft domain.Draft, files []domain.AttachmentRequest, mut access Access) !SentMail {
	mut complete := draft
	if files.len > 0 {
		// Lisible par l'utilisateur seul. smtp.compose lit encore ces fichiers après
		// ce bloc : le dossier n'est effacé qu'à la fin de la fonction.
		dir := os.join_path(os.temp_dir(), 'voodoo-${rand.uuid_v4()}')
		os.mkdir(dir, mode: 0o700)!
		defer(fn) {
			os.rmdir_all(dir) or {}
		}
		complete.attachments = fetch_files(draft.attachments, files, mut access, dir)!
	}
	email := domain.Email{
		...complete.to_email(account)!
		date:       time.now()
		message_id: '<${rand.uuid_v4()}@${account.email_address.all_after_last('@')}>'
	}
	// Le message est complet avant toute connexion.
	message := smtp.compose(email)!
	secret := access.secret(account)!
	mut client := smtp.new_smtp_client(account.outgoing)
	client.send(email, message, secret) or {
		access.check(account, err)
		return err
	}
	return SentMail{
		email:   email
		message: message
	}
}

// fetch_files lit dans `dir` les fichiers d'un message transféré. Ils viennent
// tous du même message : une seule session suffit.
fn fetch_files(attachments []domain.Attachment, files []domain.AttachmentRequest, mut access Access, dir string) ![]domain.Attachment {
	mut client := open_mailbox(files[0].account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	mut left := domain.max_attachments_bytes
	for attachment in attachments {
		if !attachment.is_remote() {
			left -= i64(os.file_size(attachment.local_path))
		}
	}
	mut ready := []domain.Attachment{cap: attachments.len}
	for attachment in attachments {
		if !attachment.is_remote() {
			ready << attachment
			continue
		}
		wanted := files.filter(it.email_id == attachment.from_email
			&& it.attachment.id == attachment.id)
		if wanted.len == 0 {
			return error('fichier introuvable : ${attachment.filename}')
		}
		file := save_attachment(wanted[0], mut client, dir, left) or {
			return error('« ${attachment.filename} » non lu sur le serveur, rien n’a été envoyé : ${describe(err)}')
		}
		left -= file.size_bytes
		ready << file
	}
	return ready
}

fn save_attachment(request domain.AttachmentRequest, mut client imap.ImapClient, dir string, limit i64) !domain.Attachment {
	mut download := storage.new_download(dir)!
	mut size := [i64(0)]
	name := client.fetch_attachment(request.folder, request.uid, request.attachment, fn [mut download, mut size, limit] (data []u8) ! {
		size[0] += data.len
		if size[0] > limit {
			return error('les pièces jointes dépassent 25 Mo au total')
		}
		download.write(data)!
	}) or {
		download.discard()
		return err
	}
	path := download.commit(name) or {
		download.discard()
		return err
	}
	return domain.Attachment{
		...request.attachment
		// Deux fichiers de même nom sont distingués sur le disque seulement.
		filename:   storage.safe_filename(name)
		local_path: path
		size_bytes: i64(os.file_size(path))
	}
}

// save_sent_copy range un message parti dans le dossier « Envoyés » du compte.
pub fn save_sent_copy(account domain.Account, sent SentMail, mut access Access) ! {
	if account.incoming.host == '' || account.outgoing.host.to_lower() in self_filing_hosts {
		return
	}
	message := smtp.sent_copy(sent.email, sent.message)!
	mut client := open_mailbox(account, transfer_timeout(message.len), mut access)!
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
pub fn receive_mail(request sync_engine.MailRequest, mut access Access) !domain.AccountSnapshot {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return sync_engine.fetch_mail(request, mut client)!
}

// search_mail cherche des messages sur le serveur, sans rien y modifier.
pub fn search_mail(request sync_engine.SearchRequest, mut access Access, stopped fn () bool) !domain.FoundMail {
	mut client := open_mailbox(request.account, imap.search_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return sync_engine.search_mail(request, mut client, stopped)!
}

// read_html lit la mise en page d'un message, vide s'il n'en a pas.
pub fn read_html(request domain.HtmlRequest, mut access Access) !string {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return client.fetch_html(request.folder, request.uid)!
}

// mark_read signale des lectures au serveur et renvoie celles qu'il a acceptées ;
// un dossier refusé n'empêche pas les autres.
pub fn mark_read(request domain.MarkRequest, mut access Access, mut errors []string) ![]domain.ReadMarks {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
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
pub fn move_mail(account domain.Account, requests []domain.MoveRequest, mut access Access, mut errors []string) ![]string {
	mut client := open_mailbox(account, imap.network_timeout, mut access)!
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
pub fn download_attachment(request domain.AttachmentRequest, mut access Access, dir string) !string {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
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

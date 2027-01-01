module services

import domain
import i18n
import os
import protocols.imap
import protocols.smtp
import rand
import storage
import sync_engine
import time

// These servers file what they send themselves: a copy would be a duplicate.
const self_filing_hosts = ['smtp.gmail.com', 'smtp.googlemail.com', 'smtp.office365.com',
	'smtp-mail.outlook.com']

const slowest_bytes_per_second = 64 * 1024

// These calls are blocking: do not run them in the interface thread.

// SentMail is a message that has left, as it was transmitted.
pub struct SentMail {
pub:
	email   domain.Email
	message []u8
}

// open_mailbox opens an IMAP session, which the caller must close.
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

// send_draft sends the draft with the credentials kept in the keyring. `files` are
// its attachments still on the server.
pub fn send_draft(account domain.Account, draft domain.Draft, files []domain.AttachmentRequest, mut access Access) !SentMail {
	mut complete := draft
	if files.len > 0 {
		// Readable by the user only. smtp.compose still reads these files after this
		// block: the folder is only removed at the end of the function.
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
	// The message is complete before any connection.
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

// fetch_files reads the files of a forwarded message into `dir`. They all come from
// the same message: a single session is enough.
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
			return error(i18n.tr('file not found: {0}', attachment.filename))
		}
		file := save_attachment(wanted[0], mut client, dir, left) or {
			return error(i18n.tr('"{0}" could not be read from the server, nothing was sent: {1}',
				attachment.filename, describe(err)))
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
			return error(i18n.tr('the attachments exceed 25 MB in total'))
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
		// Two files with the same name are only told apart on disk.
		filename:   storage.safe_filename(name)
		local_path: path
		size_bytes: i64(os.file_size(path))
	}
}

// save_sent_copy files a sent message in the account's "Sent" folder.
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

// transfer_timeout leaves enough time to transmit `size` bytes: net.imap applies
// its timeout to writing the whole message.
fn transfer_timeout(size int) time.Duration {
	return 30 * time.second + size / slowest_bytes_per_second * time.second
}

// receive_mail reads an account's mail, without changing anything on the server.
pub fn receive_mail(request sync_engine.MailRequest, mut access Access) !domain.AccountSnapshot {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return sync_engine.fetch_mail(request, mut client)!
}

// search_mail looks for messages on the server, without changing anything there.
pub fn search_mail(request sync_engine.SearchRequest, mut access Access, stopped fn () bool) !domain.FoundMail {
	mut client := open_mailbox(request.account, imap.search_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return sync_engine.search_mail(request, mut client, stopped)!
}

// read_html reads the formatted version of a message, empty if it has none.
pub fn read_html(request domain.HtmlRequest, mut access Access) !string {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	return client.fetch_html(request.folder, request.uid)!
}

// mark_read reports reads to the server and returns those it accepted; a refused
// folder does not stop the others.
pub fn mark_read(request domain.MarkRequest, mut access Access, mut errors []string) ![]domain.ReadMarks {
	mut client := open_mailbox(request.account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	mut sent := []domain.ReadMarks{}
	for marks in request.marks {
		client.mark_read(marks) or {
			errors << i18n.tr('{0}: {1}', marks.folder.name, describe(err))
			continue
		}
		sent << marks
	}
	return sent
}

// move_mail moves or deletes messages of a single account, and returns the
// identifiers of those the server processed.
pub fn move_mail(account domain.Account, requests []domain.MoveRequest, mut access Access, mut errors []string) ![]string {
	mut client := open_mailbox(account, imap.network_timeout, mut access)!
	defer {
		client.disconnect()
	}
	mut done := []string{}
	for request in requests {
		client.move_message(request) or {
			reason := describe(err)
			// The same failure often affects the whole batch.
			if reason !in errors {
				errors << reason
			}
			continue
		}
		done << request.email_id
	}
	return done
}

// describe gives every error a text: some of V's network errors have none.
pub fn describe(err IError) string {
	message := err.msg().trim_space()
	return if message == '' { i18n.tr('connection interrupted') } else { message }
}

// download_attachment saves an attachment in `dir` and returns its path.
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

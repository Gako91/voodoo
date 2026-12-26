module smtp

import net.smtp as netsmtp
import os
import protocols.mime
import protocols.tls
import time
import domain

const network_timeout = 30 * time.second
// net.smtp applique son délai à l'écriture du message entier : il doit laisser
// passer un gros fichier sur une connexion lente.
const slowest_bytes_per_second = 64 * 1024

pub struct SmtpClient {
pub mut:
	config domain.ServerConfig
}

pub fn new_smtp_client(config domain.ServerConfig) SmtpClient {
	return SmtpClient{
		config: config
	}
}

// send envoie l'e-mail à tous ses destinataires (to, cc et bcc).
pub fn (mut c SmtpClient) send(email domain.Email, password string) ! {
	// Le message est validé avant toute connexion.
	mail := build_mail(email)!
	use_tls := c.config.security != .none
	mut client := netsmtp.new_client(
		server:                 c.config.host
		port:                   c.config.port
		username:               c.config.username
		password:               password
		ssl:                    c.config.security == .ssl_tls
		starttls:               c.config.security == .starttls
		timeout:                send_timeout(mail)
		verify:                 if use_tls { tls.system_ca_bundle()! } else { '' }
		in_memory_verification: use_tls
	)!
	defer {
		client.quit() or {}
	}
	client.send(mail)!
}

fn send_timeout(mail netsmtp.Mail) time.Duration {
	mut size := 0
	for attachment in mail.text.attachments {
		size += attachment.bytes.len
	}
	for attachment in mail.attachments {
		size += attachment.bytes.len
	}
	// Le base64 ajoute un tiers.
	return transfer_timeout(size / 3 * 4)
}

// transfer_timeout laisse le temps de transmettre `size` octets.
pub fn transfer_timeout(size int) time.Duration {
	return network_timeout + size / slowest_bytes_per_second * time.second
}

// build_mail convertit un e-mail du domaine vers le format de net.smtp.
fn build_mail(email domain.Email) !netsmtp.Mail {
	if email.from.address.trim_space() == '' {
		return error('SMTP: expéditeur manquant')
	}
	if email.to.len + email.cc.len + email.bcc.len == 0 {
		return error('SMTP: aucun destinataire')
	}
	mut attachments := []netsmtp.Attachment{}
	for att in email.attachments {
		attachments << netsmtp.Attachment{
			cid:      att.content_id
			filename: mime.encode_header(att.filename)
			bytes:    os.read_bytes(att.local_path) or {
				return error('SMTP: pièce jointe illisible "${att.filename}": ${err}')
			}
		}
	}
	// net.smtp ignore Mail.attachments dès qu'un corps text ou html est présent :
	// les pièces jointes doivent alors accompagner l'un de ces corps.
	has_body := email.body_text != '' || email.body_html != ''
	return netsmtp.Mail{
		from:        format_mailbox(email.from)!
		to:          format_mailboxes(email.to)!
		cc:          format_mailboxes(email.cc)!
		bcc:         format_mailboxes(email.bcc)!
		date:        if email.date.year == 0 { time.now() } else { email.date }
		subject:     email.subject
		text:        netsmtp.Message{
			body:        email.body_text.replace('\r\n', '\n').replace('\n', '\r\n')
			attachments: if has_body { attachments } else { [] }
		}
		html:        netsmtp.Message{
			body: email.body_html
		}
		attachments: if has_body { [] } else { attachments }
	}
}

// format_mailboxes joint les adresses avec le séparateur `;` attendu par net.smtp.
fn format_mailboxes(addresses []domain.EmailAddress) !string {
	mut out := []string{cap: addresses.len}
	for address in addresses {
		out << format_mailbox(address)!
	}
	return out.join(';')
}

fn format_mailbox(mailbox domain.EmailAddress) !string {
	address := mailbox.address.trim_space()
	// Une adresse ne doit pas pouvoir introduire un autre destinataire.
	if !address.contains('@') || address.contains_any(' \t\r\n;,<>()"') {
		return error('SMTP: adresse invalide "${address}"')
	}
	name := mailbox.name.trim_space()
	if name == '' {
		return address
	}
	quoted := name.replace('\\', '\\\\').replace('"', '\\"')
	return '"${quoted}" <${address}>'
}

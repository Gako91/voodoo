module smtp

import encoding.base64
import os
import protocols.mime
import rand
import strings
import domain

const base64_line = 76

// sent_copy produit la copie d'un message envoyé, à ranger dans « Envoyés ».
// net.smtp ne donne pas accès au message qu'il a transmis : le contenu est le
// même, mais pas la mise en forme. Le champ Cci n'existe que dans cette copie.
pub fn sent_copy(email domain.Email) ![]u8 {
	if email.body_html != '' {
		return error('la copie des messages HTML n’est pas prise en charge')
	}
	mut out := strings.new_builder(4096)
	out.write_string('From: ${header_mailboxes([email.from])!}\r\n')
	for name, list in {
		'To':  email.to
		'Cc':  email.cc
		'Bcc': email.bcc
	} {
		if list.len > 0 {
			out.write_string('${name}: ${header_mailboxes(list)!}\r\n')
		}
	}
	out.write_string('Date: ${email.date.custom_format('ddd, D MMM YYYY HH:mm:ss ZZ')}\r\n')
	out.write_string('Subject: ${header_text(email.subject)}\r\nMIME-Version: 1.0\r\n')
	text := email.body_text.replace('\r\n', '\n').replace('\n', '\r\n')
	if email.attachments.len == 0 {
		write_part(mut out, 'Content-Type: text/plain; charset=UTF-8', text.bytes())
		return out
	}
	boundary := 'voodoo-${rand.uuid_v4()}'
	out.write_string('Content-Type: multipart/mixed; boundary="${boundary}"\r\n\r\n--${boundary}\r\n')
	write_part(mut out, 'Content-Type: text/plain; charset=UTF-8', text.bytes())
	for attachment in email.attachments {
		name := header_text(attachment.filename).replace('\\', '\\\\').replace('"', '\\"')
		bytes := os.read_bytes(attachment.local_path) or {
			return error('pièce jointe illisible "${attachment.filename}" : ${err}')
		}
		out.write_string('--${boundary}\r\n')
		write_part(mut out, 'Content-Type: application/octet-stream;\r\n name="${name}"\r\nContent-Disposition: attachment;\r\n filename="${name}"',
			bytes)
	}
	out.write_string('--${boundary}--\r\n')
	return out
}

fn write_part(mut out strings.Builder, headers string, content []u8) {
	out.write_string('${headers}\r\nContent-Transfer-Encoding: base64\r\n\r\n')
	encoded := base64.encode(content)
	for i := 0; i < encoded.len; i += base64_line {
		end := if i + base64_line < encoded.len { i + base64_line } else { encoded.len }
		out.write_string(encoded[i..end])
		out.write_string('\r\n')
	}
}

fn header_mailboxes(list []domain.EmailAddress) !string {
	mut out := []string{cap: list.len}
	for mailbox in list {
		// Un nom accentué est encodé, donc sans guillemets.
		out << if mailbox.name.is_ascii() {
			format_mailbox(domain.EmailAddress{ ...mailbox, name: header_text(mailbox.name) })!
		} else {
			'${header_text(mailbox.name)} <${format_mailbox(domain.EmailAddress{
				address: mailbox.address
			})!}>'
		}
	}
	return out.join(',\r\n ')
}

// header_text encode un texte sur des lignes courtes ; un saut de ligne saisi
// ne doit pas pouvoir ajouter un en-tête.
fn header_text(text string) string {
	flat := text.replace_each(['\r', ' ', '\n', ' '])
	return if flat.is_ascii() { flat } else { mime.encode_header(flat).replace(' ', '\r\n ') }
}

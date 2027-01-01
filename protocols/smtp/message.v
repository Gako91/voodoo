module smtp

import encoding.base64
import i18n
import os
import protocols.mime
import rand
import strings
import domain

const base64_line = 76

// compose produces the message transmitted to the server. Bcc recipients are not
// in it: sent_copy adds them to the copy kept by the sender.
pub fn compose(email domain.Email) ![]u8 {
	if email.body_html != '' {
		return error(i18n.tr('sending HTML messages is not supported'))
	}
	mut out := strings.new_builder(4096)
	out.write_string('From: ${header_mailboxes([email.from])!}\r\n')
	for name, list in {
		'To': email.to
		'Cc': email.cc
	} {
		if list.len > 0 {
			out.write_string('${name}: ${header_mailboxes(list)!}\r\n')
		}
	}
	if email.to.len + email.cc.len == 0 {
		out.write_string('To: undisclosed-recipients:;\r\n')
	}
	for name, ids in {
		'Message-ID':  [email.message_id]
		'In-Reply-To': [email.in_reply_to]
		'References':  email.references
	} {
		valid := ids.filter(domain.is_message_id(it))
		if valid.len > 0 {
			out.write_string('${name}: ${valid.join('\r\n ')}\r\n')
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
			return error(i18n.tr('unreadable attachment "{0}": {1}', attachment.filename, err.str()))
		}
		out.write_string('--${boundary}\r\n')
		write_part(mut out, 'Content-Type: application/octet-stream;\r\n name="${name}"\r\nContent-Disposition: attachment;\r\n filename="${name}"',
			bytes)
	}
	out.write_string('--${boundary}--\r\n')
	return out
}

// sent_copy is the message that was sent, plus the Bcc recipients.
pub fn sent_copy(email domain.Email, message []u8) ![]u8 {
	if email.bcc.len == 0 {
		return message
	}
	mut out := 'Bcc: ${header_mailboxes(email.bcc)!}\r\n'.bytes()
	out << message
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
		// A name with accents is encoded, hence without quotes.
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

// header_text encodes a text on short lines; a typed line break must not be able
// to add a header.
fn header_text(text string) string {
	flat := text.replace_each(['\r', ' ', '\n', ' '])
	return if flat.is_ascii() { flat } else { mime.encode_header(flat).replace(' ', '\r\n ') }
}

// address_of validates an address, which must not be able to smuggle in another.
fn address_of(mailbox domain.EmailAddress) !string {
	address := mailbox.address.trim_space()
	if !address.contains('@') || address.contains_any(' ;,<>()"')
		|| address.bytes().any(it < 32 || it == 127) {
		return error(i18n.tr('invalid address "{0}"', address))
	}
	if address.bytes().any(it >= 128) {
		return error(i18n.tr('address with accents not supported "{0}"', address))
	}
	return address
}

fn format_mailbox(mailbox domain.EmailAddress) !string {
	address := address_of(mailbox)!
	name := mailbox.name.trim_space()
	if name == '' {
		return address
	}
	quoted := name.replace('\\', '\\\\').replace('"', '\\"')
	return '"${quoted}" <${address}>'
}

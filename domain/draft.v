module domain

import i18n
import net.mail

// Beyond this, most servers refuse the message.
pub const max_attachments_bytes = i64(25 * 1024 * 1024)

// Draft is a message being written, as typed.
pub struct Draft {
pub mut:
	account_id string
	to         string
	cc         string
	bcc        string
	subject    string
	body       string
	// Files read on sending, from `local_path` or from the forwarded message.
	attachments []Attachment
	// Reply: identifiers of the original message and of those before it.
	in_reply_to string
	references  []string
	// Signature as written in `body`, and first line of the quoted message.
	signature   string
	quote_start string
}

// is_empty ignores what the user did not write: the account, the original
// message and the signature.
pub fn (d Draft) is_empty() bool {
	return d.to == '' && d.cc == '' && d.bcc == '' && d.subject == ''
		&& d.body.trim_space() in ['', d.signature.trim_space()] && d.attachments.len == 0
}

// to_email validates the draft and turns it into an email sent by `account`.
pub fn (d Draft) to_email(account Account) !Email {
	to := parse_addresses(d.to, i18n.mark('Invalid address in the To field'))!
	cc := parse_addresses(d.cc, i18n.mark('Invalid address in the Cc field'))!
	bcc := parse_addresses(d.bcc, i18n.mark('Invalid address in the Bcc field'))!
	if to.len + cc.len + bcc.len == 0 {
		return error(i18n.tr('Enter at least one recipient'))
	}
	return Email{
		account_id:  account.id
		from:        EmailAddress{
			name:    account.name
			address: account.email_address
		}
		to:          to
		cc:          cc
		bcc:         bcc
		subject:     d.subject.trim_space()
		body_text:   d.body
		attachments: d.attachments
		in_reply_to: d.in_reply_to
		references:  d.references
	}
}

// parse_addresses reads a comma-separated list, display names included.
fn parse_addresses(raw string, failure string) ![]EmailAddress {
	list := raw.trim(' ,\t\r\n')
	if list == '' {
		return []
	}
	parsed := mail.parse_address_list(list) or { return error(i18n.tr(failure)) }
	return parsed.map(EmailAddress{
		name:    it.name
		address: it.address
	})
}

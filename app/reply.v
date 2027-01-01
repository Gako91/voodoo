module app

import domain
import i18n
import storage

const forward_intro = i18n.mark('---------- Forwarded message ----------')

// Prefixes in every language: the original may come from anywhere.
const forward_prefixes = ['fwd:', 'fw:', 'tr:', 'tr :']

fn (mut a App) reply() {
	email := a.state.opened_email or { return }
	a.start_reply(email, reply_addresses(email), [])
}

fn (mut a App) reply_all() {
	email := a.state.opened_email or { return }
	to, cc := a.state.reply_all_addresses(email)
	a.start_reply(email, to, cc)
}

fn (mut a App) start_reply(email domain.Email, to []string, cc []string) {
	subject := if email.subject.to_lower().starts_with('re:') {
		email.subject
	} else {
		'Re: ${email.subject}'
	}
	quoted := email.body_text.split_into_lines().map('> ' + it).join('\n')
	in_reply_to, references := email.thread()
	author := if email.from.name == '' { email.from.address } else { email.from.name }
	intro := i18n.tr('{0} wrote:', author)
	a.start_draft(domain.Draft{
		account_id:  email.account_id
		in_reply_to: in_reply_to
		references:  references
		to:          to.join(', ')
		cc:          cc.join(', ')
		subject:     subject
		body:        '\n\n${intro}\n${quoted}'
		quote_start: intro
	})
}

fn reply_addresses(email domain.Email) []string {
	return if email.reply_to.len > 0 {
		email.reply_to.map(it.address)
	} else {
		[email.from.address]
	}
}

// reply_all_addresses returns the "To" and "Cc" recipients of a reply to all: each
// one only once, without the user's own addresses.
fn (s AppState) reply_all_addresses(email domain.Email) ([]string, []string) {
	mut taken := s.accounts.map(it.email_address.to_lower())
	mut to := []string{}
	mut cc := []string{}
	mut first := reply_addresses(email)
	first << email.to.map(it.address)
	for address in first {
		if address.contains('@') && address.to_lower() !in taken {
			taken << address.to_lower()
			to << address
		}
	}
	for person in email.cc {
		if person.address.contains('@') && person.address.to_lower() !in taken {
			taken << person.address.to_lower()
			cc << person.address
		}
	}
	if to.len + cc.len == 0 {
		// A message written to oneself.
		return reply_addresses(email), cc
	}
	return to, cc
}

// can_reply_all: pointless if the simple reply would go to the same people.
pub fn (s AppState) can_reply_all(email domain.Email) bool {
	to, cc := s.reply_all_addresses(email)
	return cc.len > 0 || to != reply_addresses(email)
}

// forward takes over the text and the attachments. The latter stay on the server
// until the message is sent.
fn (mut a App) forward() {
	email := a.state.opened_email or { return }
	lower := email.subject.to_lower()
	subject := if forward_prefixes.any(lower.starts_with(it)) {
		email.subject
	} else {
		'Fwd: ${email.subject}'
	}
	date := email.date
	intro := i18n.tr(forward_intro)
	day, month := '${date.day:02}', '${int(date.month):02}'
	mut lines := ['', '', intro, i18n.tr('From: {0}', mailbox(email.from))]
	lines << i18n.tr('Date: {2}-{1}-{0} at {3}', day, month, date.year.str(), date.hhmm())
	lines << i18n.tr('Subject: {0}', email.subject)
	if email.to.len > 0 {
		lines << i18n.tr('To: {0}', email.to.map(mailbox(it)).join(', '))
	}
	if email.cc.len > 0 {
		lines << i18n.tr('Cc: {0}', email.cc.map(mailbox(it)).join(', '))
	}
	lines << ['', email.body_text]
	a.start_draft(domain.Draft{
		account_id:  email.account_id
		subject:     subject
		body:        lines.join('\n')
		quote_start: intro
		attachments: email.attachments.map(domain.Attachment{
			...it
			local_path: ''
			from_email: email.id
		})
	})
}

fn mailbox(person domain.EmailAddress) string {
	return if person.name == '' { person.address } else { '${person.name} <${person.address}>' }
}

// forwarded_files lists the files of the draft to read on the server. The original
// message may have disappeared since.
fn (mut a App) forwarded_files() ![]domain.AttachmentRequest {
	mut files := []domain.AttachmentRequest{}
	mut mails := storage.new_mail_repository(&a.db)
	for attachment in a.state.draft.attachments.filter(it.is_remote()) {
		lost := i18n.tr('"{0}" is no longer available: the original message was moved or deleted. Remove this file to send the rest',
			attachment.filename)
		email := mails.get_email_by_id(attachment.from_email) or { return error(lost) }
		account := a.state.account(email.account_id) or { return error(lost) }
		if account.incoming.host == '' {
			return error(i18n.tr('This account has no IMAP server'))
		}
		folders := a.state.folders.filter(it.id == email.folder_id)
		if folders.len == 0 {
			return error(lost)
		}
		files << domain.AttachmentRequest{
			account:    account
			folder:     folders[0]
			email_id:   email.id
			uid:        email.uid
			attachment: attachment
		}
	}
	return files
}

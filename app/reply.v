module app

import domain
import storage

const forward_intro = '---------- Message transféré ----------'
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
	intro := '${author} a écrit :'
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

// reply_all_addresses renvoie les destinataires « À » et « Cc » d'une réponse à
// tous : chacun une seule fois, sans les adresses de l'utilisateur.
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
		// Un message écrit à soi-même.
		return reply_addresses(email), cc
	}
	return to, cc
}

// can_reply_all : inutile si la réponse simple irait aux mêmes personnes.
pub fn (s AppState) can_reply_all(email domain.Email) bool {
	to, cc := s.reply_all_addresses(email)
	return cc.len > 0 || to != reply_addresses(email)
}

// forward reprend le texte et les fichiers joints. Ces derniers restent sur le
// serveur jusqu'à l'envoi.
fn (mut a App) forward() {
	email := a.state.opened_email or { return }
	lower := email.subject.to_lower()
	subject := if forward_prefixes.any(lower.starts_with(it)) {
		email.subject
	} else {
		'Fwd: ${email.subject}'
	}
	date := email.date
	mut lines := ['', '', forward_intro, 'De : ${mailbox(email.from)}',
		'Date : ${date.day:02}/${int(date.month):02}/${date.year} à ${date.hhmm()}',
		'Sujet : ${email.subject}']
	if email.to.len > 0 {
		lines << 'À : ${email.to.map(mailbox(it)).join(', ')}'
	}
	if email.cc.len > 0 {
		lines << 'Cc : ${email.cc.map(mailbox(it)).join(', ')}'
	}
	lines << ['', email.body_text]
	a.start_draft(domain.Draft{
		account_id:  email.account_id
		subject:     subject
		body:        lines.join('\n')
		quote_start: forward_intro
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

// forwarded_files désigne les fichiers du brouillon à lire sur le serveur. Le
// message d'origine a pu disparaître depuis.
fn (mut a App) forwarded_files() ![]domain.AttachmentRequest {
	mut files := []domain.AttachmentRequest{}
	mut mails := storage.new_mail_repository(&a.db)
	for attachment in a.state.draft.attachments.filter(it.is_remote()) {
		lost := "« ${attachment.filename} » n'est plus accessible : le message d'origine a été déplacé ou supprimé. Retirez ce fichier pour envoyer le reste"
		email := mails.get_email_by_id(attachment.from_email) or { return error(lost) }
		account := a.state.account(email.account_id) or { return error(lost) }
		if account.incoming.host == '' {
			return error("Ce compte n'a pas de serveur IMAP")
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

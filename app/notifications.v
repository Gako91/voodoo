module app

import domain
import i18n
import storage

const max_listed_arrivals = 4

// MailNotice announces new messages; `email_id` is empty if there are several.
pub struct MailNotice {
pub:
	email_id string
	title    string
	body     string
}

// arrivals returns the unread messages this reading adds to an inbox already known.
// Call it before saving the reading.
fn (mut a App) arrivals(snapshot domain.AccountSnapshot) ![]domain.Email {
	inboxes := snapshot.folders.filter(it.folder_type == .inbox).map(it.id)
	mut repo := storage.new_folder_repository(&a.db)
	mut found := []domain.Email{}
	for update in snapshot.updates {
		known := repo.known(update.folder_id)!
		// On the first reading, everything would be "new".
		if update.folder_id !in inboxes || known.uid_validity != update.uid_validity {
			continue
		}
		mut last := u32(0)
		for uid in known.uids {
			last = if uid > last { uid } else { last }
		}
		found << update.emails.filter(!it.is_read && it.uid > last)
	}
	return found
}

// take_notice hands over the announcement of the latest messages, only once.
pub fn (mut a App) take_notice() ?MailNotice {
	mut emails := a.state.arrivals.clone()
	a.state.arrivals = []
	if emails.len == 0 || !a.state.notifies {
		return none
	}
	if emails.len == 1 {
		return MailNotice{
			email_id: emails[0].id
			title:    sender(emails[0])
			body:     one_line(emails[0].subject, i18n.tr('(no subject)'))
		}
	}
	emails.sort(a.date > b.date)
	mut lines := emails#[..max_listed_arrivals].map(i18n.tr('{0}: {1}', sender(it), one_line(it.subject,
		i18n.tr('(no subject)'))))
	if emails.len > max_listed_arrivals {
		lines << '…'
	}
	return MailNotice{
		title: i18n.trn(emails.len, '{0} new message', '{0} new messages')
		body:  lines.join('\n')
	}
}

fn sender(email domain.Email) string {
	return one_line(email.from.name, one_line(email.from.address, i18n.tr('New message')))
}

fn one_line(text string, fallback string) string {
	// fields() does not split on carriage returns.
	line := text.replace_each(['\0', ' ', '\r', ' ']).fields().join(' ')
	return if line == '' { fallback } else { line }
}

// show_mail opens the message of a notification, or the inboxes if there are
// several to show.
fn (mut a App) show_mail(id string) ! {
	mut mails := storage.new_mail_repository(&a.db)
	if email := mails.get_email_by_id(id) {
		in_common := a.state.shows_all_inboxes()
			&& a.state.inboxes().any(it.id == email.folder_id)
		a.open_folder(if in_common { all_inboxes_id } else { email.folder_id })
		a.open_email(id)!
		return
	}
	inboxes := a.state.inboxes()
	if inboxes.len > 1 {
		a.open_folder(all_inboxes_id)
	} else if inboxes.len == 1 {
		a.open_folder(inboxes[0].id)
	}
}

fn (mut a App) set_notifies(on bool) ! {
	a.state.notifies = on
	a.db.set_setting('notifications', if on { 'on' } else { 'off' })!
}

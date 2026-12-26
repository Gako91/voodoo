module app

import domain
import storage

const max_listed_arrivals = 4

// MailNotice annonce des messages arrivés ; `email_id` est vide s'il y en a plusieurs.
pub struct MailNotice {
pub:
	email_id string
	title    string
	body     string
}

// arrivals renvoie les messages non lus que ce relevé ajoute à une réception
// déjà connue. À appeler avant de l'enregistrer.
fn (mut a App) arrivals(snapshot domain.AccountSnapshot) ![]domain.Email {
	inboxes := snapshot.folders.filter(it.folder_type == .inbox).map(it.id)
	mut repo := storage.new_folder_repository(&a.db)
	mut found := []domain.Email{}
	for update in snapshot.updates {
		known := repo.known(update.folder_id)!
		// À la première lecture, tout serait « nouveau ».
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

// take_notice remet une seule fois l'annonce des derniers messages arrivés.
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
			body:     one_line(emails[0].subject, '(sans sujet)')
		}
	}
	emails.sort(a.date > b.date)
	mut lines := emails#[..max_listed_arrivals].map('${sender(it)} : ${one_line(it.subject, '(sans sujet)')}')
	if emails.len > max_listed_arrivals {
		lines << '…'
	}
	return MailNotice{
		title: '${emails.len} nouveaux messages'
		body:  lines.join('\n')
	}
}

fn sender(email domain.Email) string {
	return one_line(email.from.name, one_line(email.from.address, 'Nouveau message'))
}

fn one_line(text string, fallback string) string {
	// fields() ne coupe pas au retour chariot.
	line := text.replace_each(['\0', ' ', '\r', ' ']).fields().join(' ')
	return if line == '' { fallback } else { line }
}

// show_mail ouvre le message d'une notification, ou la réception.
fn (mut a App) show_mail(id string) ! {
	mut mails := storage.new_mail_repository(&a.db)
	if email := mails.get_email_by_id(id) {
		a.open_folder(email.folder_id)
		a.open_email(id)!
		return
	}
	for folder in a.state.folders {
		if folder.folder_type == .inbox {
			a.open_folder(folder.id)
			return
		}
	}
}

fn (mut a App) set_notifies(on bool) ! {
	a.state.notifies = on
	a.db.set_setting('notifications', if on { 'on' } else { 'off' })!
}

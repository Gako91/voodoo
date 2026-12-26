module app

import domain

// SendJob est une copie autonome de ce qu'il faut envoyer.
pub struct SendJob {
pub:
	account domain.Account
	draft   domain.Draft
}

// apply_fields mémorise les champs saisis dans la page.
pub fn (mut a App) apply_fields(fields map[string]string) {
	for name, value in fields {
		if name.starts_with('compose_') {
			// Le message est figé pendant son envoi.
			if !a.state.is_busy {
				a.apply_draft_field(name, value)
			}
		} else if name.starts_with('account_') {
			a.apply_account_field(name, value)
		} else if name.starts_with('contact_') {
			a.apply_contact_field(name, value)
		} else if name.starts_with('event_') {
			a.apply_event_field(name, value)
		}
	}
}

fn (mut a App) apply_draft_field(name string, value string) {
	match name {
		'compose_from' { a.state.draft.account_id = value }
		'compose_to' { a.state.draft.to = value }
		'compose_cc' { a.state.draft.cc = value }
		'compose_bcc' { a.state.draft.bcc = value }
		'compose_subject' { a.state.draft.subject = value }
		'compose_body' { a.state.draft.body = value }
		else {}
	}
}

fn (mut a App) apply_account_field(name string, value string) {
	match name {
		'account_client_id' {
			if mut sign_in := a.state.sign_in {
				sign_in.client_id = value
				a.state.sign_in = sign_in
			}
		}
		'account_name' { a.state.account_form.name = value }
		'account_email' { a.state.account_form.email = value }
		'account_host' { a.state.account_form.host = value }
		'account_port' { a.state.account_form.port = value }
		'account_security' { a.state.account_form.security = value }
		'account_imap_host' { a.state.account_form.imap_host = value }
		'account_imap_port' { a.state.account_form.imap_port = value }
		'account_imap_security' { a.state.account_form.imap_security = value }
		'account_caldav_url' { a.state.account_form.caldav_url = value }
		'account_username' { a.state.account_form.username = value }
		else {}
	}
}

fn (mut a App) apply_contact_field(name string, value string) {
	match name {
		'contact_first_name' { a.state.contact_form.first_name = value }
		'contact_last_name' { a.state.contact_form.last_name = value }
		'contact_organization' { a.state.contact_form.organization = value }
		'contact_job_title' { a.state.contact_form.job_title = value }
		'contact_notes' { a.state.contact_form.notes = value }
		else {
			// Lignes répétées : contact_email_0, contact_email_label_0...
			i := name.all_after_last('_').int()
			kind := name.all_before_last('_')
			if kind == 'contact_email' && i < a.state.contact_form.emails.len {
				a.state.contact_form.emails[i].address = value
			} else if kind == 'contact_email_label' && i < a.state.contact_form.emails.len {
				a.state.contact_form.emails[i].label = value
			} else if kind == 'contact_phone' && i < a.state.contact_form.phones.len {
				a.state.contact_form.phones[i].number = value
			} else if kind == 'contact_phone_label' && i < a.state.contact_form.phones.len {
				a.state.contact_form.phones[i].label = value
			}
		}
	}
}

fn (mut a App) apply_event_field(name string, value string) {
	match name {
		'event_calendar' { a.state.event_form.calendar_id = value }
		'event_title' { a.state.event_form.title = value }
		'event_location' { a.state.event_form.location = value }
		'event_description' { a.state.event_form.description = value }
		'event_start_date' { a.state.event_form.start_date = value }
		'event_start_time' { a.state.event_form.start_time = value }
		'event_end_date' { a.state.event_form.end_date = value }
		'event_end_time' { a.state.event_form.end_time = value }
		'event_all_day' { a.state.event_form.is_all_day = value == '1' }
		else {}
	}
}

pub fn (mut a App) open_compose() {
	if a.state.accounts.len == 0 {
		a.state.set_view(.settings)
		a.state.adding_account = true
		a.state.set_status("Ajoutez d'abord un compte pour envoyer des messages")
		return
	}
	if a.state.draft.is_empty() {
		// Une réponse vidée de son contenu devient un nouveau message.
		a.state.draft.in_reply_to = ''
		a.state.draft.references = []
		a.state.draft.account_id = a.state.shown_account()
	}
	a.state.set_view(.compose)
}

// shown_account est le compte du dossier affiché : un nouveau message en part.
fn (s AppState) shown_account() string {
	if folder := s.selected_folder() {
		return folder.account_id
	}
	// Dans la vue commune, seul un message ouvert désigne un compte.
	email := s.opened_email or { return '' }
	return email.account_id
}

// start_draft ouvre `draft`, sans jamais écraser un brouillon commencé.
fn (mut a App) start_draft(draft domain.Draft) {
	if a.state.is_busy || !a.state.draft.is_empty() {
		a.open_compose()
		a.state.set_status("Terminez ou supprimez d'abord ce brouillon")
		return
	}
	a.state.draft = draft
	if draft.account_id == '' {
		a.state.draft.account_id = a.state.shown_account()
	}
	a.open_compose()
}

fn (mut a App) reply() {
	email := a.state.opened_email or { return }
	subject := if email.subject.to_lower().starts_with('re:') {
		email.subject
	} else {
		'Re: ${email.subject}'
	}
	quoted := email.body_text.split_into_lines().map('> ' + it).join('\n')
	in_reply_to, references := email.thread()
	author := if email.from.name == '' { email.from.address } else { email.from.name }
	a.start_draft(domain.Draft{
		account_id:  email.account_id
		in_reply_to: in_reply_to
		references:  references
		to:          if email.reply_to.len > 0 {
			email.reply_to.map(it.address).join(', ')
		} else {
			email.from.address
		}
		subject:     subject
		body:        '\n\n${author} a écrit :\n${quoted}'
	})
}

pub fn (mut a App) discard_draft() {
	if a.state.is_busy {
		return
	}
	a.state.draft = domain.Draft{}
	a.state.set_view(.mail)
	a.state.set_status('Brouillon supprimé')
}

fn (a &App) draft_account() !domain.Account {
	if a.state.accounts.len == 0 {
		return error('Aucun compte configuré')
	}
	if a.state.draft.account_id == '' {
		return a.state.accounts[0]
	}
	for account in a.state.accounts {
		if account.id == a.state.draft.account_id {
			return account
		}
	}
	return error("Le compte d'envoi n'existe plus")
}

// queue_send valide le brouillon et le met en attente d'envoi.
pub fn (mut a App) queue_send() ! {
	if a.state.is_busy {
		return error('Un envoi est déjà en cours')
	}
	account := a.draft_account()!
	a.state.draft.to_email(account)!
	a.state.draft.attachments = check_attachments(a.state.draft.attachments)!
	a.state.is_busy = true
	a.state.send_pending = true
}

// take_send_job remet l'envoi en attente, une seule fois.
pub fn (mut a App) take_send_job() ?SendJob {
	if !a.state.send_pending {
		return none
	}
	a.state.send_pending = false
	account := a.draft_account() or {
		a.finish_send(err.msg())
		return none
	}
	return SendJob{
		account: account
		draft:   a.state.draft
	}
}

// finish_send enregistre le résultat ; en cas d'échec le brouillon est gardé.
pub fn (mut a App) finish_send(error_message string) {
	a.state.is_busy = false
	if error_message != '' {
		a.state.set_error("Échec de l'envoi : ${error_message}")
		return
	}
	a.state.draft = domain.Draft{}
	if a.state.current_view == .compose {
		a.state.set_view(.mail)
	}
	a.state.set_success('Message envoyé')
	// Sans attendre l'événement suivant : un message parti ne doit pas revenir.
	a.save_draft() or { a.state.set_error('Message envoyé. ${err}') }
}

// finish_copy fait relire « Envoyés », ou annonce que la copie a échoué.
pub fn (mut a App) finish_copy(account_id string, failure string) {
	if failure != '' {
		a.state.set_error('Message bien envoyé, mais non copié dans « Envoyés » : ${failure}')
		return
	}
	for folder in a.state.folders {
		if folder.account_id == account_id && folder.folder_type == .sent {
			a.read_again(folder.id) or { a.state.set_error('Message envoyé. ${err}') }
		}
	}
}

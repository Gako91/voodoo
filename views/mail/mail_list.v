module mail

import app
import domain
import views.markup

fn sender_name(email domain.Email) string {
	return if email.from.name == '' { email.from.address } else { email.from.name }
}

fn subject(email domain.Email) string {
	return if email.subject.trim_space() == '' { '(sans sujet)' } else { email.subject }
}

fn preview(text string) string {
	runes := text.fields().join(' ').runes()
	return if runes.len > 110 { runes[..110].string() + '…' } else { runes.string() }
}

// render_sync_status dit où en est la réception, sans interrompre la lecture.
fn render_sync_status(state app.AppState) string {
	if state.sync_error != '' && !state.is_syncing {
		return '<p class="sync failed" role="status">Réception impossible. ${markup.esc(state.sync_error)}</p>'
	}
	text := if state.is_syncing || state.sync_pending {
		'Réception en cours…'
	} else if state.synced_at != '' {
		'Actualisé à ${state.synced_at}'
	} else {
		return ''
	}
	return '<p class="sync" role="status">${text}</p>'
}

fn render_no_mail(state app.AppState) string {
	if state.accounts.len == 0 {
		return markup.empty_state('mail', 'Bienvenue', 'Ajoutez un compte pour recevoir et envoyer du courrier.') +
			'<div class="next"><button class="btn primary" data-event="open_account_form">Ajouter un compte</button></div>'
	}
	folder := state.selected_folder() or {
		if state.receives_mail() {
			return markup.empty_state('inbox', 'Aucun dossier', 'Ils apparaîtront après la première réception.')
		}
		return markup.empty_state('inbox', 'Envoi seulement', 'Pour recevoir du courrier, indiquez le serveur IMAP du compte.') +
			'<div class="next"><button class="btn" data-event="nav_settings">Ouvrir les paramètres</button></div>'
	}
	text := if folder.is_synced || !state.receives_mail() {
		'Ce dossier est vide.'
	} else {
		"Ce dossier n'a pas encore été lu."
	}
	return markup.empty_state(folder.folder_type.str(), 'Aucun message', text)
}

pub fn render_mail_list(state app.AppState) string {
	name := if folder := state.selected_folder() { folder_label(folder) } else { 'Courrier' }
	mut out := '<section class="list" aria-label="${markup.esc(name)}"><header><h1>${markup.esc(name)}</h1>'
	if state.receives_mail() {
		busy := if state.is_syncing || state.sync_pending { ' busy' } else { '' }
		out += '<button class="btn square${busy}" id="btn_sync" data-event="btn_sync" aria-label="Actualiser" title="Actualiser (F5)">${markup.icon('refresh')}</button>'
	}
	out += '</header>' + render_sync_status(state)
	if state.emails.len == 0 {
		return out + render_no_mail(state) + '</section>'
	}
	out += markup.filter('filter_${markup.esc(state.selected_folder_id)}', 'mail_items', 'Filtrer les messages')
	out += '<div class="items" id="mail_items" data-scroll>'
	for email in state.emails {
		id := markup.esc(email.id)
		class := if email.is_read { 'item mail-item' } else { 'item mail-item unread' }
		current := if email.id == state.selected_email_id { ' aria-current="true"' } else { '' }
		unread := if email.is_read { '' } else { '<span class="sr">Non lu.</span>' }
		clip := if email.attachments.len > 0 {
			markup.icon('attach') + '<span class="sr">Pièce jointe.</span>'
		} else {
			''
		}
		out += '<button class="${class}" id="email_${id}" data-event="email_${id}"${current}>'
		out += '<span class="line">${unread}<strong>${markup.esc(sender_name(email))}</strong>${clip}<time>${markup.short_date(email.date)}</time></span>'
		out += '<span class="subject">${markup.esc(subject(email))}</span>'
		out += '<span class="preview">${markup.esc(preview(email.body_text))}</span></button>'
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p></div></section>'
}

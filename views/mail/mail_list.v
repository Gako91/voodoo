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
	return if runes.len > 220 { runes[..220].string() + '…' } else { runes.string() }
}

fn count_label(count int, one string, many string) string {
	return if count < 2 { '${count} ${one}' } else { '${count} ${many}' }
}

// render_status résume le dossier et la réception au bas de la fenêtre.
fn render_status(state app.AppState) string {
	mut parts := []string{}
	if folder := state.selected_folder() {
		parts << count_label(state.emails.len, 'message', 'messages')
		unread := state.unread[folder.id]
		if unread > 0 {
			parts << count_label(unread, 'non lu', 'non lus')
		}
	}
	if state.is_syncing || state.sync_pending {
		parts << 'Réception en cours…'
	} else if state.synced_at != '' {
		parts << 'Actualisé à ${state.synced_at}'
	}
	mut out := '<footer class="status"><span role="status">${parts.join(' · ')}</span><span class="hints">'
	for key, label in {
		'↑↓':    'parcourir'
		'N':     'écrire'
		'R':     'répondre'
		'/':     'filtrer'
		'Échap': 'fermer'
	} {
		out += '<span><kbd>${key}</kbd> ${label}</span>'
	}
	return out + '</span></footer>'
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
	mut out := '<header class="bar">' + render_folder_tabs(state) + '<span class="spacer"></span>'
	if state.emails.len > 0 {
		out += markup.filter('filter_${markup.esc(state.selected_folder_id)}', 'mail_items', 'Filtrer')
	}
	if state.receives_mail() {
		busy := if state.is_syncing || state.sync_pending { ' busy' } else { '' }
		out += '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="Actualiser" title="Actualiser (F5)">${markup.icon('refresh')}</button>'
	}
	out += '</header>'
	if state.sync_error != '' && !state.is_syncing {
		out += '<p class="alert" role="status">Réception impossible. ${markup.esc(state.sync_error)}</p>'
	}
	if state.emails.len == 0 {
		return out + '<div class="blank">' + render_no_mail(state) + '</div>'
	}
	out += '<div class="list items" id="mail_items" aria-label="Messages" data-scroll>'
	for email in state.emails {
		out += render_row(email, email.id == state.selected_email_id)
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p>' + render_load_more(state) + '</div>'
}

fn render_load_more(state app.AppState) string {
	if !state.can_load_more() {
		return ''
	}
	busy := state.is_loading_older()
	disabled := if busy { ' disabled' } else { '' }
	label := if busy { 'Chargement…' } else { 'Charger des messages plus anciens' }
	return '<div class="load-more"><button class="btn" id="btn_load_more" data-event="btn_load_more"${disabled}>${label}</button></div>'
}

fn render_row(email domain.Email, selected bool) string {
	id := markup.esc(email.id)
	class := if email.is_read { 'item mail-item' } else { 'item mail-item unread' }
	current := if selected { ' aria-current="true"' } else { '' }
	unread := if email.is_read { '' } else { '<span class="sr">Non lu.</span>' }
	clip := if email.attachments.len > 0 {
		markup.icon('attach') + '<span class="sr">Pièce jointe.</span>'
	} else {
		''
	}
	return '<button class="${class}" id="email_${id}" data-event="email_${id}"${current}>' +
		'<span class="dot">${unread}</span><strong>${markup.esc(sender_name(email))}</strong>' +
		'<span class="text"><span class="subject">${markup.esc(subject(email))}</span> <span class="preview">${markup.esc(preview(email.body_text))}</span></span>' +
		'<span class="clip">${clip}</span><time>${markup.short_date(email.date)}</time></button>'
}

// render_mail réunit onglets, liste, lecture et barre d'état.
pub fn render_mail(state app.AppState) string {
	return '<section class="page mail">' + render_mail_list(state) + render_mail_view(state) +
		render_status(state) + '</section>'
}

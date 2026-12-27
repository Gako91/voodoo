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
	if state.is_searching() {
		parts << count_label(state.emails.len, 'résultat', 'résultats') +
			if state.server_search == .done && state.server_failure == '' {
				' dans Voodoo et sur le serveur'
			} else {
				' parmi les messages déjà reçus dans Voodoo'
			}
	} else if state.unread_only {
		parts << count_label(state.emails.filter(!it.is_read).len, 'message non lu', 'messages non lus') +
			if state.server_search == .done && state.server_failure == '' && !state.server_has_more {
				' dans tout le compte'
			} else {
				' parmi les messages déjà reçus dans Voodoo'
			}
	} else if state.selected_folder_id != '' {
		parts << count_label(state.emails.len, 'message', 'messages')
		unread := if state.shows_all_inboxes() {
			inbox_unread(state)
		} else {
			state.unread[state.selected_folder_id]
		}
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
			'<div class="next"><button class="btn primary" data-event="open_account_form">Ajouter un compte</button> <button class="btn" data-event="btn_tour">Visite guidée</button></div>'
	}
	if state.is_searching() {
		place := if state.server_search == .done && state.server_failure == '' {
			'Ni dans Voodoo, ni sur le serveur.'
		} else {
			'La recherche porte sur les messages déjà reçus dans Voodoo, dans tous les dossiers.'
		}
		button := render_server_search(state)
		return markup.empty_state('search', 'Aucun résultat', place) + if button == '' {
			''
		} else {
			'<div class="next">${button}</div>'
		}
	}
	if state.unread_only {
		button := render_server_search(state)
		title, text := if button == '' {
			'Tout est lu', 'Aucun message non lu dans ce compte.'
		} else {
			'Aucun message non lu', 'Rien parmi les messages déjà reçus dans Voodoo.'
		}
		return markup.empty_state('unread', title, text) + if button == '' {
			''
		} else {
			'<div class="next">${button}</div>'
		}
	}
	if state.shows_all_inboxes() {
		return markup.empty_state('inbox', 'Aucun message', 'Les réceptions de vos comptes sont vides, ou pas encore lues.')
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
	if state.is_searching() {
		out += markup.search_box('mail_search', state.search, 'Chercher partout') +
			render_close_search(state)
	} else if state.folders.len > 0 {
		list := if state.unread_only { 'unread' } else { markup.esc(state.selected_folder_id) }
		out += markup.filter('filter_${list}', 'mail_items', 'Filtrer')
	}
	if state.receives_mail() {
		busy := if state.is_syncing || state.sync_pending { ' busy' } else { '' }
		out += '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="Actualiser" title="Actualiser (F5)">${markup.icon('refresh')}</button>'
	}
	out += '</header>'
	if state.sync_error != '' && !state.is_syncing {
		out += '<p class="alert" role="status">Réception impossible. ${markup.esc(state.sync_error)}</p>'
	}
	if state.server_failure != '' {
		out += '<p class="alert" role="status">Recherche incomplète sur le serveur. ${markup.esc(state.server_failure)}</p>'
	}
	if state.emails.len == 0 {
		return out + '<div class="blank">' + render_no_mail(state) + '</div>'
	}
	out += '<div class="list items" id="mail_items" aria-label="Messages" data-scroll>'
	if !state.is_searching() {
		out += '<button class="search-all" id="btn_search_all" data-find hidden>${markup.icon('search')}<span></span><kbd>Entrée</kbd></button>'
	}
	if state.is_searching() || state.unread_only {
		out += render_server_search(state)
	}
	for email in state.emails {
		out += render_row(state, email)
	}
	return out + '<p class="no-match" hidden>Aucun résultat</p>' + render_load_more(state) + '</div>'
}

// render_server_search étend la recherche à ce que Voodoo n'a pas reçu.
fn render_server_search(state app.AppState) string {
	is_busy := state.server_search == .wanted
	if !is_busy && !state.can_search_server() {
		return ''
	}
	label := if is_busy {
		'Recherche sur le serveur…'
	} else if state.server_failure != '' {
		'Chercher à nouveau sur le serveur'
	} else if state.server_search == .done && state.shows_unread() {
		'Le serveur a d’autres non lus : lire la suite'
	} else if state.server_search == .done {
		'Le serveur a d’autres résultats : chercher la suite'
	} else {
		'Chercher aussi sur le serveur'
	}
	disabled := if is_busy { ' disabled' } else { '' }
	return '<button class="search-all" id="btn_search_server" data-event="btn_search_server"${disabled}>${markup.icon('search')}<span>${label}</span></button>'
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

// render_close_search revient au dossier ; Échap ferme d'abord le message ouvert.
fn render_close_search(state app.AppState) string {
	cancel := if state.opened_email == none { ' data-cancel' } else { '' }
	return '<button class="btn quiet square" id="btn_close_search" data-event="btn_close_search"${cancel} aria-label="Quitter la recherche" title="Quitter la recherche (Échap)">${markup.icon('close')}</button>'
}

// short_address réduit une adresse à son domaine s'il suffit à la reconnaître.
fn short_address(state app.AppState, account domain.Account) string {
	host := account.email_address.all_after_last('@')
	same := state.accounts.filter(it.email_address.all_after_last('@') == host)
	return if same.len > 1 { account.email_address } else { host }
}

// render_place nomme le dossier d'un résultat, et son compte s'il y en a
// plusieurs ; dans la vue commune, le compte suffit, et pour les non lus d'un
// compte, le dossier.
fn render_place(state app.AppState, email domain.Email) string {
	if state.shows_all_inboxes() && !state.is_searching() {
		account := state.account(email.account_id) or { return '' }
		address := markup.esc(account.email_address)
		return '<span class="folder account" title="${address}">${markup.esc(short_address(state, account))}</span> '
	}
	if !state.is_searching() && !state.unread_only {
		return ''
	}
	for folder in state.folders {
		if folder.id == email.folder_id {
			mut place := folder_label(folder)
			if state.accounts.len > 1 && state.is_searching() {
				if account := state.account(folder.account_id) {
					place += ' · ${account.email_address}'
				}
			}
			return '<span class="folder">${markup.esc(place)}</span> '
		}
	}
	return ''
}

// sender_attributes décrit l'expéditeur à la bulle qui l'ajoute aux contacts.
fn sender_attributes(state app.AppState, email domain.Email) string {
	if !state.can_be_contact(email.from) {
		return ''
	}
	known := if email.from.address.to_lower() in state.known_addresses { ' data-known' } else { '' }
	return ' data-sender="${markup.esc(email.from.address)}"${known}'
}

fn render_row(state app.AppState, email domain.Email) string {
	id := markup.esc(email.id)
	class := if email.is_read { 'item mail-item' } else { 'item mail-item unread' }
	current := if email.id == state.selected_email_id { ' aria-current="true"' } else { '' }
	unread := if email.is_read { '' } else { '<span class="sr">Non lu.</span>' }
	clip := if email.attachments.len > 0 {
		markup.icon('attach') + '<span class="sr">Pièce jointe.</span>'
	} else {
		''
	}
	return '<button class="${class}" id="email_${id}" data-event="email_${id}"${current}>' +
		'<span class="dot">${unread}</span><strong${sender_attributes(state, email)}>${markup.esc(sender_name(email))}</strong>' +
		'<span class="text">${render_place(state, email)}<span class="subject">${markup.esc(subject(email))}</span> <span class="preview">${markup.esc(preview(email.body_text))}</span></span>' +
		'<span class="clip">${clip}</span><time>${markup.short_date(email.date)}</time></button>'
}

// render_mail réunit onglets, liste, lecture et barre d'état.
pub fn render_mail(state app.AppState) string {
	return '<section class="page mail">' + render_mail_list(state) + render_mail_view(state) +
		render_status(state) + '</section>'
}

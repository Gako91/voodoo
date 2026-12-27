module mail

import app
import domain
import views.markup

fn folder_label(folder domain.Folder) string {
	return match folder.folder_type {
		.inbox { 'Réception' }
		.sent { 'Envoyés' }
		.drafts { 'Brouillons' }
		.trash { 'Corbeille' }
		.spam { 'Indésirables' }
		.archive { 'Archives' }
		.custom { folder.name }
	}
}

// render_account_menu nomme le compte affiché et mène aux autres. Avec un seul
// compte, il n'apprendrait rien. `shown_id` est vide pour la vue commune.
fn render_account_menu(state app.AppState, shown_id string) string {
	if state.accounts.len < 2 {
		return ''
	}
	mut choices := ''
	mut elsewhere := 0
	for account in state.accounts {
		folders := state.folders.filter(it.account_id == account.id)
		inboxes := folders.filter(it.folder_type == .inbox)
		address := '${markup.avatar(account.email_address)}<span>${markup.esc(account.email_address)}</span>'
		if folders.len == 0 {
			reason := if account.incoming.host == '' {
				'Envoi seulement'
			} else {
				'Pas encore reçu'
			}
			choices += '<button class="choice account" disabled>${address}<small>${reason}</small></button>'
			continue
		}
		home := if inboxes.len > 0 { inboxes[0] } else { folders[0] }
		count := state.unread[home.id]
		is_current := account.id == shown_id
		if !is_current {
			elsewhere += count
		}
		current := if is_current { ' aria-current="true"' } else { '' }
		choices += '<button class="choice account" id="account_${markup.esc(account.id)}" data-event="folder_${markup.esc(home.id)}"${current}>${address}${render_count(count, 'non lus')}</button>'
	}
	if state.has_all_inboxes() {
		current := if shown_id == '' { ' aria-current="true"' } else { '' }
		choices = '<button class="choice account" id="account_all" data-event="folder_${app.all_inboxes_id}"${current}>${all_accounts}${render_count(inbox_unread(state), 'non lus')}</button>' +
			choices
	}
	title, label, dot := if shown := state.account(shown_id) {
		// Un nombre passerait pour celui du compte affiché.
		hint := '${elsewhere} non lus dans les autres comptes'
		email := markup.esc(shown.email_address)
		'Compte affiché : ${email}', '${markup.avatar(shown.email_address)}<span>${email}</span>', if elsewhere > 0 {
			'<i class="elsewhere" role="img" aria-label="${hint}" title="${hint}"></i>'
		} else {
			''
		}
	} else {
		'Réceptions de tous les comptes', all_accounts, ''
	}
	return '<details class="menu accounts" id="account_menu"><summary class="tab" title="${title}">${label}${dot}${markup.icon('down')}</summary><div class="popup" id="account_popup" data-scroll>${choices}</div></details>'
}

const all_accounts = '<span class="avatar all">${markup.icon('inbox')}</span><span>Tous les comptes</span>'

pub fn inbox_unread(state app.AppState) int {
	mut total := 0
	for folder in state.inboxes() {
		total += state.unread[folder.id]
	}
	return total
}

fn render_count(count int, label string) string {
	return if count > 0 {
		'<b class="count" aria-label="${count} ${label}" title="${count} ${label}">${count}</b>'
	} else {
		''
	}
}

// render_folder_tabs montre le compte affiché, ses dossiers usuels en onglets et
// les autres dans un menu.
fn render_folder_tabs(state app.AppState) string {
	if state.shows_all_inboxes() {
		return render_account_menu(state, '')
	}
	selected := state.selected_folder() or { return '<h1>Courrier</h1>' }
	folders := state.folders.filter(it.account_id == selected.account_id)
	mut out := render_account_menu(state, selected.account_id)
	out += '<div class="tabs" role="group" aria-label="Dossiers">'
	for folder in folders.filter(it.folder_type != .custom) {
		out += render_folder_tab(state, folder)
	}
	out += render_unread_tab(state) + '</div>'
	others := folders.filter(it.folder_type == .custom)
	if others.len == 0 {
		return out
	}
	is_other := selected.folder_type == .custom && is_shown(state, selected)
	// Le nom d'un dossier personnel est le seul moyen de le reconnaître.
	label, current := if is_other {
		'<span>${markup.esc(folder_label(selected))}</span>', ' aria-current="true"'
	} else {
		render_tip('Autres dossiers'), ''
	}
	out += '<details class="menu folders" id="folder_menu"><summary class="tab" aria-label="Autres dossiers"${current}>${markup.icon('custom')}${label}${markup.icon('down')}</summary><div class="popup" id="folder_popup" data-scroll>'
	for folder in others {
		out += render_folder(state, folder)
	}
	return out + '</div></details>'
}

// render_tip montre un nom au survol ; le bouton le porte aussi en aria-label.
fn render_tip(text string) string {
	return '<span class="tip" aria-hidden="true">${markup.esc(text)}</span>'
}

fn is_shown(state app.AppState, folder domain.Folder) bool {
	return folder.id == state.selected_folder_id && !state.is_searching() && !state.unread_only
}

// render_unread_tab mène aux messages non lus de tous les dossiers du compte.
fn render_unread_tab(state app.AppState) string {
	current := if state.shows_unread() { ' aria-current="true"' } else { '' }
	return '<button class="tab" id="tab_unread" data-event="btn_unread" aria-label="Tous les non lus"${current}>${markup.icon('unread')}${render_tip('Tous les non lus')}</button>'
}

// render_folder_tab montre un dossier usuel par son icône.
fn render_folder_tab(state app.AppState, folder domain.Folder) string {
	id := markup.esc(folder.id)
	count := state.unread[folder.id]
	label := folder_label(folder)
	unread := if count > 0 { ', ${count} non lus' } else { '' }
	current := if is_shown(state, folder) { ' aria-current="true"' } else { '' }
	return '<button class="tab" id="tab_${id}" data-event="folder_${id}" aria-label="${label}${unread}"${current}>${markup.icon(folder.folder_type.str())}${render_count(count, 'non lus')}${render_tip(label)}</button>'
}

fn render_folder(state app.AppState, folder domain.Folder) string {
	id := markup.esc(folder.id)
	current := if is_shown(state, folder) { ' aria-current="true"' } else { '' }
	return '<button class="choice" id="choice_${id}" data-event="folder_${id}"${current}><span>${markup.esc(folder_label(folder))}</span>${render_count(state.unread[folder.id], 'non lus')}</button>'
}

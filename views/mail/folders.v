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
// compte, il n'apprendrait rien.
fn render_account_menu(state app.AppState, shown_id string) string {
	shown := state.account(shown_id) or { return '' }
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
		is_shown := account.id == shown_id
		if !is_shown {
			elsewhere += count
		}
		current := if is_shown { ' aria-current="true"' } else { '' }
		choices += '<button class="choice account" id="account_${markup.esc(account.id)}" data-event="folder_${markup.esc(home.id)}"${current}>${address}${render_count(count, 'non lus')}</button>'
	}
	email := markup.esc(shown.email_address)
	// Un nombre passerait pour celui du compte affiché.
	hint := '${elsewhere} non lus dans les autres comptes'
	dot := if elsewhere > 0 {
		'<i class="elsewhere" role="img" aria-label="${hint}" title="${hint}"></i>'
	} else {
		''
	}
	return '<details class="menu accounts" id="account_menu"><summary class="tab" title="Compte affiché : ${email}">${markup.avatar(shown.email_address)}<span>${email}</span>${dot}${markup.icon('down')}</summary><div class="popup" id="account_popup" data-scroll>${choices}</div></details>'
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
	selected := state.selected_folder() or { return '<h1>Courrier</h1>' }
	folders := state.folders.filter(it.account_id == selected.account_id)
	mut out := render_account_menu(state, selected.account_id)
	out += '<div class="tabs" role="group" aria-label="Dossiers">'
	for folder in folders.filter(it.folder_type != .custom) {
		out += render_folder(state, folder, 'tab')
	}
	out += '</div>'
	others := folders.filter(it.folder_type == .custom)
	if others.len == 0 {
		return out
	}
	is_other := selected.folder_type == .custom && !state.is_searching()
	label := if is_other { folder_label(selected) } else { 'Autres dossiers' }
	current := if is_other { ' aria-current="true"' } else { '' }
	out += '<details class="menu" id="folder_menu"><summary class="tab"${current}><span>${markup.esc(label)}</span>${markup.icon('down')}</summary><div class="popup" id="folder_popup" data-scroll>'
	for folder in others {
		out += render_folder(state, folder, 'choice')
	}
	return out + '</div></details>'
}

fn render_folder(state app.AppState, folder domain.Folder, class string) string {
	id := markup.esc(folder.id)
	current := if folder.id == state.selected_folder_id && !state.is_searching() {
		' aria-current="true"'
	} else {
		''
	}
	badge := render_count(state.unread[folder.id], 'non lus')
	return '<button class="${class}" id="${class}_${id}" data-event="folder_${id}"${current}><span>${markup.esc(folder_label(folder))}</span>${badge}</button>'
}

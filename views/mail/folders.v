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

// render_folder_tabs montre les dossiers usuels du compte affiché en onglets ;
// les autres dossiers et comptes sont dans un menu.
fn render_folder_tabs(state app.AppState) string {
	selected := state.selected_folder() or { return '<h1>Courrier</h1>' }
	usual := state.folders.filter(it.account_id == selected.account_id && it.folder_type != .custom)
	mut out := '<div class="tabs" role="group" aria-label="Dossiers">'
	for folder in usual {
		out += render_folder(state, folder, 'tab')
	}
	out += '</div>'
	if usual.len == state.folders.len {
		return out
	}
	is_other := selected.folder_type == .custom && !state.is_searching()
	label := if is_other {
		folder_label(selected)
	} else {
		'Autres dossiers'
	}
	current := if is_other { ' aria-current="true"' } else { '' }
	out += '<details class="menu" id="folder_menu"><summary class="tab"${current}><span>${markup.esc(label)}</span>${markup.icon('down')}</summary><div class="popup" id="folder_popup" data-scroll>'
	several := state.accounts.len > 1
	for account in state.accounts {
		// Avec un seul compte, les onglets montrent déjà les dossiers usuels.
		folders := state.folders.filter(it.account_id == account.id
			&& (several || it.folder_type == .custom))
		if several && folders.len > 0 {
			out += '<h2>${markup.esc(account.email_address)}</h2>'
		}
		for folder in folders {
			out += render_folder(state, folder, 'choice')
		}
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
	count := state.unread[folder.id]
	badge := if count > 0 {
		'<span class="count" aria-label="${count} non lus">${count}</span>'
	} else {
		''
	}
	return '<button class="${class}" id="${class}_${id}" data-event="folder_${id}"${current}><span>${markup.esc(folder_label(folder))}</span>${badge}</button>'
}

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

pub fn render_folders_view(state app.AppState) string {
	owners := state.accounts.filter(fn [state] (a domain.Account) bool {
		return state.folders.any(it.account_id == a.id)
	})
	mut out := '<div class="folders">'
	for account in owners {
		if owners.len > 1 {
			out += '<h2 class="owner">${markup.esc(account.email_address)}</h2>'
		}
		for folder in state.folders.filter(it.account_id == account.id) {
			out += render_folder(state, folder)
		}
	}
	return out + '</div>'
}

fn render_folder(state app.AppState, folder domain.Folder) string {
	id := markup.esc(folder.id)
	label := markup.esc(folder_label(folder))
	active := state.current_view == .mail && folder.id == state.selected_folder_id
	current := if active { ' aria-current="true"' } else { '' }
	count := state.unread[folder.id]
	badge := if count > 0 {
		'<span class="badge" aria-label="${count} non lus">${count}</span>'
	} else {
		''
	}
	return '<button class="nav folder" id="folder_${id}" data-event="folder_${id}" title="${label}"${current}>${markup.icon(folder.folder_type.str())}<span>${label}</span>${badge}</button>'
}

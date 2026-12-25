module mail

import app
import domain
import views.markup

const folders = [
	domain.Folder{ id: 'inbox', name: 'Réception' },
	domain.Folder{ id: 'sent', name: 'Envoyés' },
	domain.Folder{ id: 'drafts', name: 'Brouillons' },
	domain.Folder{ id: 'archive', name: 'Archives' },
	domain.Folder{ id: 'trash', name: 'Corbeille' },
]

fn folder_name(id string) string {
	for folder in folders {
		if folder.id == id {
			return folder.name
		}
	}
	return id
}

pub fn render_folders_view(state app.AppState) string {
	mut out := '<div class="folders">'
	for folder in folders {
		active := state.current_view == .mail && folder.id == state.selected_folder_id
		current := if active { ' aria-current="true"' } else { '' }
		count := state.unread[folder.id]
		badge := if count > 0 {
			'<span class="badge" aria-label="${count} non lus">${count}</span>'
		} else {
			''
		}
		out += '<button class="nav folder" id="folder_${folder.id}" data-event="folder_${folder.id}"${current}>${markup.icon(folder.id)}<span>${folder.name}</span>${badge}</button>'
	}
	return out + '</div>'
}

module mail

import domain
import views.markup

pub struct FoldersView {}

pub fn render_folders_view(folders []domain.Folder) string {
	mut out := '<section class="folders">'
	out += '<button class="btn primary" data-event="btn_compose">✏️  Nouveau message</button>'
	out += '<h2>DOSSIERS</h2>'

	default_folders := [
		domain.Folder{ id: 'inbox', name: 'Boîte de réception', unread_cnt: 3 },
		domain.Folder{ id: 'sent', name: 'Envoyés', unread_cnt: 0 },
		domain.Folder{ id: 'drafts', name: 'Brouillons', unread_cnt: 1 },
		domain.Folder{ id: 'archive', name: 'Archives', unread_cnt: 0 },
		domain.Folder{ id: 'trash', name: 'Corbeille', unread_cnt: 0 },
	]

	folder_list := if folders.len > 0 { folders } else { default_folders }

	for folder in folder_list {
		unread_str := if folder.unread_cnt > 0 { ' (${folder.unread_cnt})' } else { '' }
		out += '<button class="folder" data-event="folder_${markup.esc(folder.id)}">${markup.esc(folder.name)}${unread_str}</button>'
	}
	return out + '</section>'
}

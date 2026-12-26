module views

import app
import views.markup
import views.mail
import views.calendar
import views.contacts
import views.settings

fn nav_button(name string, label string, key int, active bool, unread int) string {
	current := if active { ' aria-current="page"' } else { '' }
	badge := if unread > 0 {
		'<span class="badge">${if unread > 99 { '99+' } else { unread.str() }}<span class="sr"> non lus</span></span>'
	} else {
		''
	}
	return '<button class="nav" id="nav_${name}" data-event="nav_${name}" title="${label} (${key})"${current}>${markup.icon(name)}<span class="sr">${label}</span>${badge}</button>'
}

fn inbox_unread(state app.AppState) int {
	mut total := 0
	for folder in state.folders {
		if folder.folder_type == .inbox {
			total += state.unread[folder.id]
		}
	}
	return total
}

// render_shell produit le HTML complet de la fenêtre pour l'état donné.
pub fn render_shell(state app.AppState) string {
	view := state.current_view
	compose := if state.is_busy {
		'Envoi en cours…'
	} else if state.draft.is_empty() {
		'Nouveau message'
	} else {
		'Mon brouillon'
	}
	// Demandes de tâches de fond, lancées par le script.
	sync := if state.wants_sync() { ' data-sync' } else { '' }
	calendars := if state.wants_calendar_sync() { ' data-calendars' } else { '' }
	online := if state.wants_online_edit() { ' data-online' } else { '' }
	mark := if state.wants_mark() { ' data-mark' } else { '' }
	download := if state.downloads.len > 0 { ' data-download' } else { '' }
	move := if state.wants_move() { ' data-move' } else { '' }
	layout := if state.wants_html() { ' data-layout' } else { '' }
	sign_in := if state.wants_sign_in() { ' data-signin' } else { '' }
	search := if state.wants_server_search() { ' data-remote' } else { '' }
	mut out := '<div class="shell" data-theme="${state.theme}"${sync}${calendars}${online}${mark}${move}${download}${layout}${sign_in}${search}><nav class="rail" aria-label="Navigation">'
	pending := if state.is_busy || !state.draft.is_empty() { ' pending' } else { '' }
	out += '<button class="nav write${pending}" id="btn_compose" data-event="btn_compose" title="${compose} (N)">${markup.icon('edit')}<span class="sr">${compose}</span></button>'
	out += nav_button('mail', 'Courrier', 1, view in [.mail, .compose], inbox_unread(state))
	out += nav_button('calendar', 'Calendrier', 2, view == .calendar, 0)
	out += nav_button('contacts', 'Contacts', 3, view == .contacts, 0)
	out += '<span class="spacer"></span>'
	out += nav_button('settings', 'Paramètres', 4, view == .settings, 0)
	out += '</nav><main class="content">'

	out += match view {
		.mail { mail.render_mail(state) }
		.compose { mail.render_compose_view(state) }
		.calendar { calendar.render_calendar_view(state) }
		.contacts { contacts.render_contacts(state) }
		.settings { settings.render_settings(state) }
	}

	out += '</main></div>'
	if state.status_message != '' {
		out += '<div id="notice" data-kind="${state.status_kind}" hidden>${markup.esc(state.status_message)}</div>'
	}
	return out
}

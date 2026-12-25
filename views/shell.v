module views

import app
import views.markup
import views.mail
import views.calendar
import views.contacts
import views.settings

fn nav_button(name string, label string, key int, active bool) string {
	current := if active { ' aria-current="page"' } else { '' }
	return '<button class="nav" id="nav_${name}" data-event="nav_${name}" title="${label} (${key})"${current}>${markup.icon(name)}<span>${label}</span></button>'
}

// render_shell produit le HTML complet de la fenêtre pour l'état donné.
pub fn render_shell(state app.AppState) string {
	view := state.current_view
	in_mail := view in [.mail, .compose]
	compose := if state.is_busy {
		'Envoi en cours…'
	} else if state.draft.is_empty() {
		'Nouveau message'
	} else {
		'Mon brouillon'
	}
	// Demandes de tâches de fond, lancées par le script.
	sync := if state.sync_pending { ' data-sync' } else { '' }
	download := if state.downloads.len > 0 { ' data-download' } else { '' }
	mut out := '<div class="shell" data-theme="${state.theme}"${sync}${download}><nav class="sidebar" aria-label="Navigation"><div class="brand">Voodoo</div>'
	out += '<button class="btn primary wide" id="btn_compose" data-event="btn_compose" title="${compose} (N)">${markup.icon('edit')}<span>${compose}</span></button>'
	out += '<div class="group">'
	out += nav_button('mail', 'Courrier', 1, in_mail)
	if in_mail {
		out += mail.render_folders_view(state)
	}
	out += nav_button('calendar', 'Calendrier', 2, view == .calendar)
	out += nav_button('contacts', 'Contacts', 3, view == .contacts)
	out += '</div><div class="group bottom">'
	out += nav_button('settings', 'Paramètres', 4, view == .settings)
	out += '</div></nav><main class="content">'

	out += match view {
		.mail { mail.render_mail_list(state) + mail.render_mail_view(state) }
		.compose { mail.render_compose_view(state) }
		.calendar { calendar.render_calendar_view(state) }
		.contacts { contacts.render_contact_list(state) + contacts.render_contact_pane(state) }
		.settings { settings.render_settings(state) }
	}

	out += '</main></div>'
	if state.status_message != '' {
		out += '<div id="notice" data-kind="${state.status_kind}" hidden>${markup.esc(state.status_message)}</div>'
	}
	return out
}

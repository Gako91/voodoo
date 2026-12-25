module views

import app
import views.markup
import views.mail
import views.calendar
import views.contacts
import views.settings

fn nav_button(event string, label string, active bool) string {
	class := if active { 'nav active' } else { 'nav' }
	return '<button class="${class}" data-event="${event}">${label}</button>'
}

// render_shell produit le HTML complet de la fenêtre pour l'état donné.
pub fn render_shell(state app.AppState) string {
	mut out := '<div class="shell"><nav class="sidebar"><div class="brand">VOODOO</div>'
	out += nav_button('nav_mail', '📨  E-mails', state.current_view == .mail)
	out += nav_button('nav_calendar', '📅  Calendrier', state.current_view == .calendar)
	out += nav_button('nav_contacts', '📇  Contacts', state.current_view == .contacts)
	out += nav_button('nav_settings', '⚙️  Paramètres', state.current_view == .settings)
	out += '</nav><main class="content">'

	match state.current_view {
		.mail {
			out += '<div class="mail">'
			out += mail.render_folders_view([])
			out += mail.render_mail_list([])
			out += '</div>'
		}
		.calendar {
			out += '<div class="page">' + calendar.render_calendar_view([]) + '</div>'
		}
		.contacts {
			out += '<div class="page">' + contacts.render_contact_list([]) + '</div>'
		}
		.settings {
			out += '<div class="page">'
			out += settings.render_accounts_settings([])
			out += settings.render_preferences()
			out += '</div>'
		}
	}

	out += '</main><footer class="status" id="status_text">Statut : ${markup.esc(state.status_message)}</footer></div>'
	return out
}

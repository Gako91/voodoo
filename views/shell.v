module views

import json2
import app
import i18n
import views.markup
import views.mail
import views.calendar
import views.contacts
import views.settings

fn nav_button(name string, label string, key int, active bool, unread int) string {
	current := if active { ' aria-current="page"' } else { '' }
	badge := if unread > 0 {
		'<span class="badge">${if unread > 99 { '99+' } else { unread.str() }}<span class="sr"> ${i18n.tr('unread')}</span></span>'
	} else {
		''
	}
	return '<button class="nav" id="nav_${name}" data-event="nav_${name}" title="${label} (${key})"${current}>${markup.icon(name)}<span class="sr">${label}</span>${badge}</button>'
}

// page_texts gives the script the texts of the static page, and its own: the
// language may change after the page is loaded.
fn page_texts() map[string]string {
	return {
		'Sender':                          i18n.tr('Sender')
		'Add to contacts':                 i18n.tr('Add to contacts')
		'Already in your contacts':        i18n.tr('Already in your contacts')
		'Contacts':                        i18n.tr('Contacts')
		'Cancel':                          i18n.tr('Cancel')
		'Delete':                          i18n.tr('Delete')
		'Search for "{0}" in all folders': i18n.tr('Search for "{0}" in all folders')
	}
}

// render_shell produces the complete HTML of the window for the given state.
pub fn render_shell(state app.AppState) string {
	view := state.current_view
	compose := if state.is_busy {
		i18n.tr('Sending…')
	} else if state.draft.is_empty() {
		i18n.tr('New message')
	} else {
		i18n.tr('My draft')
	}
	// Requests for background tasks, started by the script.
	sync := if state.wants_sync() { ' data-sync' } else { '' }
	calendars := if state.wants_calendar_sync() { ' data-calendars' } else { '' }
	online := if state.wants_online_edit() { ' data-online' } else { '' }
	mark := if state.wants_mark() { ' data-mark' } else { '' }
	download := if state.downloads.len > 0 { ' data-download' } else { '' }
	move := if state.wants_move() { ' data-move' } else { '' }
	layout := if state.wants_html() { ' data-layout' } else { '' }
	sign_in := if state.wants_sign_in() { ' data-signin' } else { '' }
	search := if state.wants_server_search() { ' data-remote' } else { '' }
	// During the tour, only its buttons respond.
	frozen := if state.tour_step >= 0 { ' inert' } else { '' }
	mut out := '<div class="shell"${frozen} data-lang="${i18n.code()}" data-texts="${markup.esc(json2.encode(page_texts()))}" data-theme="${state.theme}"${sync}${calendars}${online}${mark}${move}${download}${layout}${sign_in}${search}><nav class="rail" aria-label="${i18n.tr('Navigation')}">'
	pending := if state.is_busy || !state.draft.is_empty() { ' pending' } else { '' }
	out += '<button class="nav write${pending}" id="btn_compose" data-event="btn_compose" title="${compose} (N)">${markup.icon('edit')}<span class="sr">${compose}</span></button>'
	out += nav_button('mail', i18n.tr('Mail'), 1, view in [.mail, .compose], mail.inbox_unread(state))
	out += nav_button('calendar', i18n.tr('Calendar'), 2, view == .calendar, 0)
	out += nav_button('contacts', i18n.tr('Contacts'), 3, view == .contacts, 0)
	out += '<span class="spacer"></span>'
	out += nav_button('settings', i18n.tr('Settings'), 4, view == .settings, 0)
	out += '</nav><main class="content">'

	out += match view {
		.mail { mail.render_mail(state) }
		.compose { mail.render_compose_view(state) }
		.calendar { calendar.render_calendar_view(state) }
		.contacts { contacts.render_contacts(state) }
		.settings { settings.render_settings(state) }
	}

	out += '</main></div>' + render_tour(state)
	if state.status_message != '' {
		out += '<div id="notice" data-kind="${state.status_kind}" hidden>${markup.esc(state.status_message)}</div>'
	}
	return out
}

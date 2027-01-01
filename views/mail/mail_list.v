module mail

import app
import domain
import i18n
import views.markup

fn sender_name(email domain.Email) string {
	return if email.from.name == '' { email.from.address } else { email.from.name }
}

fn subject(email domain.Email) string {
	return if email.subject.trim_space() == '' { i18n.tr('(no subject)') } else { email.subject }
}

fn preview(text string) string {
	runes := text.fields().join(' ').runes()
	return if runes.len > 220 { runes[..220].string() + '…' } else { runes.string() }
}

// render_status sums up the folder and the sync at the bottom of the window.
fn render_status(state app.AppState) string {
	mut parts := []string{}
	if state.is_searching() {
		found := state.emails.len
		parts << if state.server_search == .done && state.server_failure == '' {
			i18n.trn(found, '{0} result in Voodoo and on the server',
				'{0} results in Voodoo and on the server')
		} else {
			i18n.trn(found, '{0} result among the messages already received in Voodoo',
				'{0} results among the messages already received in Voodoo')
		}
	} else if state.unread_only {
		unread := state.emails.filter(!it.is_read).len
		parts << if state.server_search == .done && state.server_failure == ''
			&& !state.server_has_more {
			i18n.trn(unread, '{0} unread message in the whole account',
				'{0} unread messages in the whole account')
		} else {
			i18n.trn(unread, '{0} unread message among the messages already received in Voodoo',
				'{0} unread messages among the messages already received in Voodoo')
		}
	} else if state.selected_folder_id != '' {
		parts << i18n.trn(state.emails.len, '{0} message', '{0} messages')
		unread := if state.shows_all_inboxes() {
			inbox_unread(state)
		} else {
			state.unread[state.selected_folder_id]
		}
		if unread > 0 {
			parts << unread_label(unread)
		}
	}
	if state.is_syncing || state.sync_pending {
		parts << i18n.tr('Receiving…')
	} else if state.synced_at != '' {
		parts << i18n.tr('Refreshed at {0}', state.synced_at)
	}
	mut out := '<footer class="status"><span role="status">${parts.join(' · ')}</span><span class="hints">'
	for key, label in {
		'↑↓':           i18n.tr('browse')
		'N':            i18n.tr('write')
		'R':            i18n.tr('reply')
		'/':            i18n.tr('filter')
		i18n.tr('Esc'): i18n.tr('close')
	} {
		out += '<span><kbd>${key}</kbd> ${label}</span>'
	}
	return out + '</span></footer>'
}

fn render_no_mail(state app.AppState) string {
	if state.accounts.len == 0 {
		return markup.empty_state('mail', i18n.tr('Welcome'), i18n.tr('Add an account to receive and send mail.')) +
			'<div class="next"><button class="btn primary" data-event="open_account_form">${i18n.tr('Add an account')}</button> <button class="btn" data-event="btn_tour">${i18n.tr('Guided tour')}</button></div>'
	}
	if state.is_searching() {
		place := if state.server_search == .done && state.server_failure == '' {
			i18n.tr('Neither in Voodoo nor on the server.')
		} else {
			i18n.tr('The search covers the messages already received in Voodoo, in all folders.')
		}
		button := render_server_search(state)
		return markup.empty_state('search', i18n.tr('No results'), place) + if button == '' {
			''
		} else {
			'<div class="next">${button}</div>'
		}
	}
	if state.unread_only {
		button := render_server_search(state)
		title, text := if button == '' {
			i18n.tr('All read'), i18n.tr('No unread messages in this account.')
		} else {
			i18n.tr('No unread messages'), i18n.tr('Nothing among the messages already received in Voodoo.')
		}
		return markup.empty_state('unread', title, text) + if button == '' {
			''
		} else {
			'<div class="next">${button}</div>'
		}
	}
	if state.shows_all_inboxes() {
		return markup.empty_state('inbox', i18n.tr('No messages'), i18n.tr('The inboxes of your accounts are empty, or not read yet.'))
	}
	folder := state.selected_folder() or {
		if state.receives_mail() {
			return markup.empty_state('inbox', i18n.tr('No folders'), i18n.tr('They will appear after the first sync.'))
		}
		return markup.empty_state('inbox', i18n.tr('Send only'), i18n.tr('To receive mail, enter the IMAP server of the account.')) +
			'<div class="next"><button class="btn" data-event="nav_settings">${i18n.tr('Open settings')}</button></div>'
	}
	text := if folder.is_synced || !state.receives_mail() {
		i18n.tr('This folder is empty.')
	} else {
		i18n.tr('This folder has not been read yet.')
	}
	return markup.empty_state(folder.folder_type.str(), i18n.tr('No messages'), text)
}

pub fn render_mail_list(state app.AppState) string {
	mut out := '<header class="bar">' + render_folder_tabs(state) + '<span class="spacer"></span>'
	if state.is_searching() {
		out += markup.search_box('mail_search', state.search, i18n.tr('Search everywhere')) +
			render_close_search(state)
	} else if state.folders.len > 0 {
		list := if state.unread_only { 'unread' } else { markup.esc(state.selected_folder_id) }
		out += markup.filter('filter_${list}', 'mail_items', i18n.tr('Filter'))
	}
	if state.receives_mail() {
		busy := if state.is_syncing || state.sync_pending { ' busy' } else { '' }
		out += '<button class="btn quiet square${busy}" id="btn_sync" data-event="btn_sync" aria-label="${i18n.tr('Refresh')}" title="${i18n.tr('Refresh (F5)')}">${markup.icon('refresh')}</button>'
	}
	out += '</header>'
	if state.sync_error != '' && !state.is_syncing {
		out += '<p class="alert" role="status">${i18n.tr('Cannot receive mail.')} ${markup.esc(state.sync_error)}</p>'
	}
	if state.server_failure != '' {
		out += '<p class="alert" role="status">${i18n.tr('Incomplete search on the server.')} ${markup.esc(state.server_failure)}</p>'
	}
	if state.emails.len == 0 {
		return out + '<div class="blank">' + render_no_mail(state) + '</div>'
	}
	out += '<div class="list items" id="mail_items" aria-label="${i18n.tr('Messages')}" data-scroll>'
	if !state.is_searching() {
		out += '<button class="search-all" id="btn_search_all" data-find hidden>${markup.icon('search')}<span></span><kbd>${i18n.tr('Enter')}</kbd></button>'
	}
	if state.is_searching() || state.unread_only {
		out += render_server_search(state)
	}
	for email in state.emails {
		out += render_row(state, email)
	}
	return out + '<p class="no-match" hidden>${i18n.tr('No results')}</p>' + render_load_more(state) + '</div>'
}

// render_server_search extends the search to what Voodoo has not received.
fn render_server_search(state app.AppState) string {
	is_busy := state.server_search == .wanted
	if !is_busy && !state.can_search_server() {
		return ''
	}
	label := if is_busy {
		i18n.tr('Searching the server…')
	} else if state.server_failure != '' {
		i18n.tr('Search the server again')
	} else if state.server_search == .done && state.shows_unread() {
		i18n.tr('The server has more unread messages: read more')
	} else if state.server_search == .done {
		i18n.tr('The server has more results: search further')
	} else {
		i18n.tr('Also search the server')
	}
	disabled := if is_busy { ' disabled' } else { '' }
	return '<button class="search-all" id="btn_search_server" data-event="btn_search_server"${disabled}>${markup.icon('search')}<span>${label}</span></button>'
}

fn render_load_more(state app.AppState) string {
	if !state.can_load_more() {
		return ''
	}
	busy := state.is_loading_older()
	disabled := if busy { ' disabled' } else { '' }
	label := if busy { i18n.tr('Loading…') } else { i18n.tr('Load older messages') }
	return '<div class="load-more"><button class="btn" id="btn_load_more" data-event="btn_load_more"${disabled}>${label}</button></div>'
}

// render_close_search goes back to the folder; Escape closes the open message first.
fn render_close_search(state app.AppState) string {
	cancel := if state.opened_email == none { ' data-cancel' } else { '' }
	return '<button class="btn quiet square" id="btn_close_search" data-event="btn_close_search"${cancel} aria-label="${i18n.tr('Leave the search')}" title="${i18n.tr('Leave the search (Esc)')}">${markup.icon('close')}</button>'
}

// short_address reduces an address to its domain if that is enough to recognize it.
fn short_address(state app.AppState, account domain.Account) string {
	host := account.email_address.all_after_last('@')
	same := state.accounts.filter(it.email_address.all_after_last('@') == host)
	return if same.len > 1 { account.email_address } else { host }
}

// render_place names the folder of a result, and its account if there are several; in
// the common view the account is enough, and for the unread messages of an account,
// the folder.
fn render_place(state app.AppState, email domain.Email) string {
	if state.shows_all_inboxes() && !state.is_searching() {
		account := state.account(email.account_id) or { return '' }
		address := markup.esc(account.email_address)
		return '<span class="folder account" title="${address}">${markup.esc(short_address(state, account))}</span> '
	}
	if !state.is_searching() && !state.unread_only {
		return ''
	}
	for folder in state.folders {
		if folder.id == email.folder_id {
			mut place := folder_label(folder)
			if state.accounts.len > 1 && state.is_searching() {
				if account := state.account(folder.account_id) {
					place += ' · ${account.email_address}'
				}
			}
			return '<span class="folder">${markup.esc(place)}</span> '
		}
	}
	return ''
}

// sender_attributes describes the sender to the bubble that adds them to the
// contacts.
fn sender_attributes(state app.AppState, email domain.Email) string {
	if !state.can_be_contact(email.from) {
		return ''
	}
	known := if email.from.address.to_lower() in state.known_addresses { ' data-known' } else { '' }
	return ' data-sender="${markup.esc(email.from.address)}"${known}'
}

fn render_row(state app.AppState, email domain.Email) string {
	id := markup.esc(email.id)
	class := if email.is_read { 'item mail-item' } else { 'item mail-item unread' }
	current := if email.id == state.selected_email_id { ' aria-current="true"' } else { '' }
	unread := if email.is_read { '' } else { '<span class="sr">${i18n.tr('Unread.')}</span>' }
	clip := if email.attachments.len > 0 {
		markup.icon('attach') + '<span class="sr">${i18n.tr('Attachment.')}</span>'
	} else {
		''
	}
	return '<button class="${class}" id="email_${id}" data-event="email_${id}"${current}>' +
		'<span class="dot">${unread}</span><strong${sender_attributes(state, email)}>${markup.esc(sender_name(email))}</strong>' +
		'<span class="text">${render_place(state, email)}<span class="subject">${markup.esc(subject(email))}</span> <span class="preview">${markup.esc(preview(email.body_text))}</span></span>' +
		'<span class="clip">${clip}</span><time>${markup.short_date(email.date)}</time></button>'
}

// render_mail brings together tabs, list, reader and status bar.
pub fn render_mail(state app.AppState) string {
	return '<section class="page mail">' + render_mail_list(state) + render_mail_view(state) +
		render_status(state) + '</section>'
}

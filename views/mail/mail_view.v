module mail

import app
import domain
import i18n
import views.markup

// render_mail_view shows the open message below the list, or nothing.
pub fn render_mail_view(state app.AppState) string {
	email := state.opened_email or { return '' }
	name := sender_name(email)
	mut out := '<div class="splitter" id="splitter" role="separator" aria-orientation="horizontal" aria-label="${i18n.tr('Reader height')}" tabindex="0"></div>'
	out += '<article class="reader" aria-label="${i18n.tr('Message')}"><header><h1>${markup.esc(subject(email))}</h1>'
	out += '<button class="btn primary" data-event="btn_reply" title="${i18n.tr('Reply (R)')}">${markup.icon('reply')}<span>${i18n.tr('Reply')}</span></button>'
	if state.can_reply_all(email) {
		out += '<button class="btn quiet square" data-event="btn_reply_all" aria-label="${i18n.tr('Reply all')}" title="${i18n.tr('Reply all (A)')}">${markup.icon('reply-all')}</button>'
	}
	out += '<button class="btn quiet square" data-event="btn_forward" aria-label="${i18n.tr('Forward')}" title="${i18n.tr('Forward (F)')}">${markup.icon('forward')}</button>'
	if state.can_move(email) {
		out += render_move_menu(state, email) + render_delete(state, email)
	}
	out += '<button class="btn quiet square" data-event="btn_close_mail" data-cancel aria-label="${i18n.tr('Close the message')}" title="${i18n.tr('Close (Esc)')}">${markup.icon('close')}</button></header>'
	out += '<div class="columns" id="reader_${markup.esc(email.id)}" data-scroll>'
	out += render_body(state, email)
	out += '<aside><div class="sender">${markup.avatar(name)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(email.from.address)}</span></div></div>'
	// Before the recipients, whose list can be very long.
	out += render_attachments(state, email) + '<dl>'
	out += '<div><dt>${i18n.tr('Date')}</dt><dd>${markup.long_date(email.date).capitalize()}, ${email.date.hhmm()}</dd></div>'
	out += render_recipients(i18n.tr('To'), email.to) + render_recipients(i18n.tr('Cc'), email.cc) + '</dl>'
	out += render_layout_choice(state, email)
	return out + '</aside></div></article>'
}

// render_body reserves the layout frame, which the script fills, or shows the plain
// text.
fn render_body(state app.AppState, email domain.Email) string {
	if state.shows_html() {
		mut out := '<div class="message">'
		if !state.remote_images {
			out += '<p class="blocked" id="blocked_images" hidden><span>${i18n.tr('Remote images hidden: showing them may tell the sender that you read the message.')}</span><button class="btn" id="btn_images" data-event="btn_images">${i18n.tr('Show images')}</button></p>'
		}
		return out +
			'<iframe class="layout" id="mail_layout" title="${i18n.tr('Message content')}" sandbox="allow-same-origin allow-popups" data-message="${markup.esc(email.id)}" data-images="${state.remote_images}"></iframe></div>'
	}
	if email.body_text == '' {
		return '<p class="body muted">${i18n.tr('This message contains no text.')}</p>'
	}
	return '<div class="body">${markup.esc(email.body_text)}</div>'
}

// render_layout_choice switches from the layout to plain text, and back.
fn render_layout_choice(state app.AppState, email domain.Email) string {
	if state.reading_html || state.wants_html() {
		return '<p class="muted">${i18n.tr('Reading the layout…')}</p>'
	}
	if state.html_failed == email.id {
		return '<p class="muted">${i18n.tr('Layout not loaded: only the text is shown.')}</p>'
	}
	if !email.has_html {
		return ''
	}
	return if state.plain_text {
		'<button class="btn" id="btn_layout" data-event="btn_layout">${i18n.tr('Show the layout')}</button>'
	} else {
		'<button class="btn" id="btn_plain_text" data-event="btn_plain_text">${i18n.tr('Show plain text')}</button>'
	}
}

// render_move_menu lists the other folders of the account.
fn render_move_menu(state app.AppState, email domain.Email) string {
	targets := state.folders.filter(it.account_id == email.account_id && it.id != email.folder_id)
	if targets.len == 0 {
		return ''
	}
	mut out := '<details class="menu move" id="move_menu"><summary class="btn quiet"><span>${i18n.tr('Move')}</span>${markup.icon('down')}</summary><div class="popup" id="move_popup" data-scroll>'
	for folder in targets {
		out += '<button class="choice" data-event="move_${markup.esc(folder.id)}"><span>${markup.esc(folder_label(folder))}</span></button>'
	}
	return out + '</div></details>'
}

// render_delete asks for confirmation when the deletion is permanent.
fn render_delete(state app.AppState, email domain.Email) string {
	confirm := if state.trash_for(email) == none {
		' data-confirm="${i18n.tr('Permanently delete this message?')}"'
	} else {
		''
	}
	return '<button class="btn quiet square" data-event="btn_delete_mail"${confirm} aria-label="${i18n.tr('Delete the message')}" title="${i18n.tr('Delete (Del)')}">${markup.icon('trash')}</button>'
}

fn render_recipients(label string, list []domain.EmailAddress) string {
	if list.len == 0 {
		return ''
	}
	names := list.map(if it.name == '' { it.address } else { '${it.name} <${it.address}>' })
	return '<div><dt>${label}</dt><dd>${markup.esc(names.join(', '))}</dd></div>'
}

fn render_attachments(state app.AppState, email domain.Email) string {
	if email.attachments.len == 0 {
		return ''
	}
	mut out := '<ul class="attachments" aria-label="${i18n.tr('Attachments')}">'
	for i, a in email.attachments {
		name := markup.esc(a.filename)
		busy := state.is_downloading(email.id, a.id)
		disabled := if busy { ' disabled' } else { '' }
		label := if busy { i18n.tr('Downloading…') } else { size_label(a.size_bytes) }
		icon := if busy { 'attach' } else { 'download' }
		out += '<li><button class="btn" id="download_${i}" data-event="download_${i}" title="${i18n.tr('Download {0}', name)}"${disabled}>${markup.icon(icon)}<span>${name}</span><span class="muted">${label}</span></button></li>'
	}
	return out + '</ul>'
}

fn size_label(bytes i64) string {
	return if bytes < 1024 * 1024 {
		i18n.tr('{0} KB', ((bytes + 1023) / 1024).str())
	} else {
		size := '${f64(bytes) / (1024 * 1024):.1f}'
		i18n.tr('{0}.{1} MB', size.all_before('.'), size.all_after('.'))
	}
}

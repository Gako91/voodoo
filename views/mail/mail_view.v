module mail

import app
import domain
import views.markup

// render_mail_view affiche le message ouvert sous la liste, ou rien.
pub fn render_mail_view(state app.AppState) string {
	email := state.opened_email or { return '' }
	name := sender_name(email)
	mut out := '<div class="splitter" id="splitter" role="separator" aria-orientation="horizontal" aria-label="Hauteur de la lecture" tabindex="0"></div>'
	out += '<article class="reader" aria-label="Message"><header><h1>${markup.esc(subject(email))}</h1>'
	out += '<button class="btn primary" data-event="btn_reply" title="Répondre (R)">${markup.icon('reply')}<span>Répondre</span></button>'
	if state.can_reply_all(email) {
		out += '<button class="btn quiet square" data-event="btn_reply_all" aria-label="Répondre à tous" title="Répondre à tous (A)">${markup.icon('reply-all')}</button>'
	}
	out += '<button class="btn quiet square" data-event="btn_forward" aria-label="Transférer" title="Transférer (F)">${markup.icon('forward')}</button>'
	if state.can_move(email) {
		out += render_move_menu(state, email) + render_delete(state, email)
	}
	out += '<button class="btn quiet square" data-event="btn_close_mail" data-cancel aria-label="Fermer le message" title="Fermer (Échap)">${markup.icon('close')}</button></header>'
	out += '<div class="columns" id="reader_${markup.esc(email.id)}" data-scroll>'
	out += render_body(state, email)
	out += '<aside><div class="sender">${markup.avatar(name)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(email.from.address)}</span></div></div>'
	// Avant les destinataires, dont la liste peut être très longue.
	out += render_attachments(state, email) + '<dl>'
	out += '<div><dt>Date</dt><dd>${markup.long_date(email.date).capitalize()}, ${email.date.hhmm()}</dd></div>'
	out += render_recipients('À', email.to) + render_recipients('Cc', email.cc) + '</dl>'
	out += render_layout_choice(state, email)
	return out + '</aside></div></article>'
}

// render_body réserve le cadre de la mise en page, que le script remplit, ou
// montre le texte seul.
fn render_body(state app.AppState, email domain.Email) string {
	if state.shows_html() {
		mut out := '<div class="message">'
		if !state.remote_images {
			out += '<p class="blocked" id="blocked_images" hidden><span>Images distantes masquées : les afficher peut signaler votre lecture à l’expéditeur.</span><button class="btn" id="btn_images" data-event="btn_images">Afficher les images</button></p>'
		}
		return out +
			'<iframe class="layout" id="mail_layout" title="Contenu du message" sandbox="allow-same-origin allow-popups" data-message="${markup.esc(email.id)}" data-images="${state.remote_images}"></iframe></div>'
	}
	if email.body_text == '' {
		return '<p class="body muted">Ce message ne contient pas de texte.</p>'
	}
	return '<div class="body">${markup.esc(email.body_text)}</div>'
}

// render_layout_choice passe de la mise en page au texte seul, et inversement.
fn render_layout_choice(state app.AppState, email domain.Email) string {
	if state.reading_html || state.wants_html() {
		return '<p class="muted">Lecture de la mise en page…</p>'
	}
	if state.html_failed == email.id {
		return '<p class="muted">Mise en page non chargée : seul le texte est affiché.</p>'
	}
	if !email.has_html {
		return ''
	}
	return if state.plain_text {
		'<button class="btn" id="btn_layout" data-event="btn_layout">Voir la mise en page</button>'
	} else {
		'<button class="btn" id="btn_plain_text" data-event="btn_plain_text">Voir le texte seul</button>'
	}
}

// render_move_menu liste les autres dossiers du compte.
fn render_move_menu(state app.AppState, email domain.Email) string {
	targets := state.folders.filter(it.account_id == email.account_id && it.id != email.folder_id)
	if targets.len == 0 {
		return ''
	}
	mut out := '<details class="menu move" id="move_menu"><summary class="btn quiet"><span>Déplacer</span>${markup.icon('down')}</summary><div class="popup" id="move_popup" data-scroll>'
	for folder in targets {
		out += '<button class="choice" data-event="move_${markup.esc(folder.id)}"><span>${markup.esc(folder_label(folder))}</span></button>'
	}
	return out + '</div></details>'
}

// render_delete demande confirmation quand la suppression est définitive.
fn render_delete(state app.AppState, email domain.Email) string {
	confirm := if state.trash_for(email) == none {
		' data-confirm="Supprimer définitivement ce message ?"'
	} else {
		''
	}
	return '<button class="btn quiet square" data-event="btn_delete_mail"${confirm} aria-label="Supprimer le message" title="Supprimer (Suppr)">${markup.icon('trash')}</button>'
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
	mut out := '<ul class="attachments" aria-label="Pièces jointes">'
	for i, a in email.attachments {
		name := markup.esc(a.filename)
		busy := state.is_downloading(email.id, a.id)
		disabled := if busy { ' disabled' } else { '' }
		label := if busy { 'Téléchargement…' } else { size_label(a.size_bytes) }
		icon := if busy { 'attach' } else { 'download' }
		out += '<li><button class="btn" id="download_${i}" data-event="download_${i}" title="Télécharger ${name}"${disabled}>${markup.icon(icon)}<span>${name}</span><span class="muted">${label}</span></button></li>'
	}
	return out + '</ul>'
}

fn size_label(bytes i64) string {
	return if bytes < 1024 * 1024 {
		'${(bytes + 1023) / 1024} Ko'
	} else {
		'${f64(bytes) / (1024 * 1024):.1f} Mo'.replace('.', ',')
	}
}

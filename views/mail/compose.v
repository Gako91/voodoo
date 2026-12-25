module mail

import app
import domain
import views.markup

// render_compose_view affiche le brouillon, figé pendant l'envoi.
pub fn render_compose_view(state app.AppState) string {
	draft := state.draft
	busy := state.is_busy
	disabled := if busy { ' disabled' } else { '' }
	send := if busy { 'Envoi en cours…' } else { 'Envoyer' }
	mut out := '<section class="page compose"><header class="bar"><h1>Nouveau message</h1><span class="spacer"></span>'
	out += '<button class="btn quiet danger" data-event="btn_discard_draft" data-confirm="Supprimer ce brouillon ?"${disabled}>Supprimer</button>'
	out += '<button class="btn" id="btn_attach" data-event="btn_attach" title="Joindre des fichiers"${disabled}>${markup.icon('attach')}<span>Joindre</span></button>'
	out += '<button class="btn quiet" data-event="nav_mail" data-cancel title="Le brouillon est gardé (Échap)">Fermer</button>'
	out += '<button class="btn primary" data-event="btn_send_mail" data-submit title="Ctrl+Entrée"${disabled}>${markup.icon('sent')}<span>${send}</span></button></header><div class="sheet">'
	out += '<div class="field"><label for="compose_from">De</label><select id="compose_from" name="compose_from"${disabled}>'
	for account in state.accounts {
		selected := if account.id == draft.account_id { ' selected' } else { '' }
		label := if account.name == '' {
			account.email_address
		} else {
			'${account.name} <${account.email_address}>'
		}
		out += '<option value="${markup.esc(account.id)}"${selected}>${markup.esc(label)}</option>'
	}
	out += '</select></div>'
	out += markup.field(
		name:        'compose_to'
		label:       'À'
		value:       draft.to
		placeholder: 'Adresses séparées par des virgules'
		disabled:    busy
		autofocus:   draft.to == ''
	)
	open := if draft.cc != '' || draft.bcc != '' { ' open' } else { '' }
	out += '<details${open}><summary>Copie et copie cachée</summary>'
	out += markup.field(name: 'compose_cc', label: 'Cc', value: draft.cc, disabled: busy)
	out += markup.field(name: 'compose_bcc', label: 'Cci', value: draft.bcc, disabled: busy)
	out += '</details>'
	out += markup.field(
		name:     'compose_subject'
		label:    'Sujet'
		value:    draft.subject
		disabled: busy
	)
	out += render_draft_attachments(draft.attachments, disabled)
	focus := if draft.to == '' { '' } else { ' data-autofocus' }
	// Le premier saut de ligne est ignoré par HTML : il protège celui du message.
	out += '<textarea class="letter" id="compose_body" name="compose_body" aria-label="Message" placeholder="Votre message"${disabled}${focus}>\n${markup.esc(draft.body)}</textarea>'
	return out + '</div></section>'
}

fn render_draft_attachments(list []domain.Attachment, disabled string) string {
	if list.len == 0 {
		return ''
	}
	mut out := '<div class="joined"><span class="label">Fichiers</span><ul aria-label="Pièces jointes">'
	for i, a in list {
		name := markup.esc(a.filename)
		out += '<li>${markup.icon('attach')}<span class="name" title="${name}">${name}</span><span class="muted">${size_label(a.size_bytes)}</span>'
		out += '<button data-event="detach_${i}" aria-label="Retirer ${name}" title="Retirer"${disabled}>${markup.icon('close')}</button></li>'
	}
	return out + '</ul></div>'
}

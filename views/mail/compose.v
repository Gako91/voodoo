module mail

import app
import domain
import i18n
import views.markup

// render_compose_view shows the draft, frozen while sending.
pub fn render_compose_view(state app.AppState) string {
	draft := state.draft
	busy := state.is_busy
	disabled := if busy { ' disabled' } else { '' }
	send := if busy { i18n.tr('Sending…') } else { i18n.tr('Send') }
	mut out := '<section class="page compose"><header class="bar"><h1>${i18n.tr('New message')}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet danger" data-event="btn_discard_draft" data-confirm="${i18n.tr('Delete this draft?')}"${disabled}>${i18n.tr('Delete')}</button>'
	out += '<button class="btn" id="btn_attach" data-event="btn_attach" title="${i18n.tr('Attach files')}"${disabled}>${markup.icon('attach')}<span>${i18n.tr('Attach')}</span></button>'
	out += '<button class="btn quiet" data-event="nav_mail" data-cancel title="${i18n.tr('The draft is kept (Esc)')}">${i18n.tr('Close')}</button>'
	out += '<button class="btn primary" data-event="btn_send_mail" data-submit title="${i18n.tr('Ctrl+Enter')}"${disabled}>${markup.icon('sent')}<span>${send}</span></button></header><div class="sheet">'
	out += '<div class="field"><label for="compose_from">${i18n.tr('From')}</label><select id="compose_from" name="compose_from"${disabled}>'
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
		label:       i18n.tr('To')
		value:       draft.to
		placeholder: i18n.tr('Addresses separated by commas')
		disabled:    busy
		autofocus:   draft.to == ''
	)
	open := if draft.cc != '' || draft.bcc != '' { ' open' } else { '' }
	out += '<details${open}><summary>${i18n.tr('Cc and Bcc')}</summary>'
	out += markup.field(name: 'compose_cc', label: i18n.tr('Cc'), value: draft.cc, disabled: busy)
	out += markup.field(
		name:     'compose_bcc'
		label:    i18n.tr('Bcc')
		value:    draft.bcc
		disabled: busy
	)
	out += '</details>'
	out += markup.field(
		name:     'compose_subject'
		label:    i18n.tr('Subject')
		value:    draft.subject
		disabled: busy
	)
	out += render_draft_attachments(draft.attachments, disabled)
	focus := if draft.to == '' { '' } else { ' data-autofocus' }
	// HTML ignores the first line break: it protects the one in the message.
	out += '<textarea class="letter" id="compose_body" name="compose_body" aria-label="${i18n.tr('Message')}" placeholder="${i18n.tr('Your message')}"${disabled}${focus}>\n${markup.esc(draft.body)}</textarea>'
	return out + '</div></section>'
}

fn render_draft_attachments(list []domain.Attachment, disabled string) string {
	if list.len == 0 {
		return ''
	}
	mut out := '<div class="joined"><span class="label">${i18n.tr('Files')}</span><ul aria-label="${i18n.tr('Attachments')}">'
	for i, a in list {
		name := markup.esc(a.filename)
		out += '<li>${markup.icon('attach')}<span class="name" title="${name}">${name}</span><span class="muted">${size_label(a.size_bytes)}</span>'
		out += '<button data-event="detach_${i}" aria-label="${i18n.tr('Remove {0}', name)}" title="${i18n.tr('Remove')}"${disabled}>${markup.icon('close')}</button></li>'
	}
	return out + '</ul></div>'
}

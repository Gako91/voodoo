module settings

import app
import domain
import i18n
import views.markup

// render_settings brings together the settings, or the form to add an account.
pub fn render_settings(state app.AppState) string {
	if sign_in := state.sign_in {
		return render_sign_in(sign_in)
	}
	if state.adding_account {
		return render_account_form(state.account_form)
	}
	return '<section class="page"><header class="bar"><h1>${i18n.tr('Settings')}</h1></header><div class="settings" id="settings" data-scroll>' +
		render_accounts_settings(state.accounts) + render_preferences(state) +
		'</div></section>'
}

pub fn render_accounts_settings(accounts []domain.Account) string {
	mut out := '<section><header><h2>${i18n.tr('Accounts')}</h2><button class="btn" data-event="btn_add_account">${markup.icon('plus')}<span>${i18n.tr('Add')}</span></button></header>'
	if accounts.len == 0 {
		return out +
			'<p class="muted">${i18n.tr('Add an account to receive and send mail.')}</p></section>'
	}
	out += '<div class="rows">'
	for acc in accounts {
		name := if acc.name == '' { acc.email_address } else { acc.name }
		usage := if acc.incoming.host == '' {
			i18n.tr('send only')
		} else {
			i18n.tr('receive and send')
		}
		out += '<div class="row">${markup.avatar(acc.email_address)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(acc.email_address)} · ${usage}</span></div>'
		out += '<button class="btn" data-event="edit_account_${markup.esc(acc.id)}">${i18n.tr('Edit')}</button>'
		out += '<button class="btn quiet danger" data-event="delete_account_${markup.esc(acc.id)}" data-confirm="${i18n.tr('Delete this account and its credentials?')}">${i18n.tr('Delete')}</button></div>'
	}
	return out + '</div></section>'
}

fn render_server(title string, hint string, prefix string, host string, port string, security string, example string) string {
	mut out := '<fieldset><legend>${title}</legend>'
	if hint != '' {
		out += '<p class="muted">${hint}</p>'
	}
	out += markup.field(
		name:        '${prefix}host'
		label:       i18n.tr('Server')
		value:       host
		placeholder: example
	)
	out += '<div class="pair"><div class="field"><label for="${prefix}security">${i18n.tr('Security')}</label><select id="${prefix}security" name="${prefix}security">'
	for value, label in {
		'ssl_tls':  'SSL/TLS'
		'starttls': 'STARTTLS'
	} {
		selected := if value == security { ' selected' } else { '' }
		out += '<option value="${value}"${selected}>${label}</option>'
	}
	return out + '</select></div>' +
		markup.field(name: '${prefix}port', label: i18n.tr('Port'), value: port) + '</div></fieldset>'
}

fn render_signature(signature string) string {
	return '<fieldset><legend>${i18n.tr('Signature')}</legend><p class="muted">${i18n.tr('Added at the end of your new messages, and before the quoted text in a reply or a forward.')}</p>' +
		markup.textarea('account_signature', i18n.tr('Text'), signature) + '</fieldset>'
}

pub fn render_account_form(form domain.AccountForm) string {
	if form.provider != .none {
		return render_provider_account(form)
	}
	is_new := form.id == ''
	title := if is_new { i18n.tr('New account') } else { i18n.tr('Edit the account') }
	mut out := '<section class="page"><header class="bar"><h1>${title}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>${i18n.tr('Cancel')}</button>'
	out += '<button class="btn primary" data-event="btn_save_account" data-submit>${i18n.tr('Save')}</button></header><div class="settings form" id="account_editor" data-scroll>'
	if is_new {
		out += render_sign_in_choice()
	}
	out += '<div class="pair">' +
		markup.field(
			name:      'account_name'
			label:     i18n.tr('Display name')
			value:     form.name
			autofocus: true
		)
	out += markup.field(name: 'account_email', label: i18n.tr('Email address'), value: form.email) + '</div>'
	out += '<div class="pair">' +
		markup.field(
			name:        'account_username'
			label:       i18n.tr('Username')
			value:       form.username
			placeholder: i18n.tr('If different from the address')
		)
	// No name attribute: the script only sends it when saving.
	keep := if is_new { '' } else { i18n.tr('Empty: unchanged') }
	out += '<div class="field"><label for="account_password">${i18n.tr('Password')}</label><input id="account_password" type="password" placeholder="${keep}" data-keep></div></div>'
	out += '<p class="muted">${i18n.tr('The password is kept in the keyring of your system.')}</p>'
	out += render_signature(form.signature)
	out += '<div class="pair servers">'
	out += render_server(i18n.tr('Receiving (IMAP)'), i18n.tr('Leave empty for a send-only account.'), 'account_imap_',
		form.imap_host, form.imap_port, form.imap_security, 'imap.example.com')
	out += render_server(i18n.tr('Sending (SMTP)'), '', 'account_', form.host, form.port, form.security, 'smtp.example.com')
	out += '</div><fieldset><legend>${i18n.tr('Calendar (CalDAV)')}</legend><p class="muted">${i18n.tr('Optional. Uses the username and password above.')}</p>'
	out += markup.field(
		name:        'account_caldav_url'
		label:       i18n.tr('Address')
		value:       form.caldav_url
		placeholder: 'https://cloud.example.com'
	)
	out += '</fieldset><fieldset><legend>${i18n.tr('Contacts (CardDAV)')}</legend><p class="muted">${i18n.tr('Optional. Often the same address as the calendar.')}</p>'
	out += markup.field(
		name:        'account_carddav_url'
		label:       i18n.tr('Address')
		value:       form.carddav_url
		placeholder: 'https://cloud.example.com'
	)
	return out + '</fieldset></div></section>'
}

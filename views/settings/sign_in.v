module settings

import app
import domain
import i18n
import views.markup

// render_sign_in asks for Voodoo's client ID at the provider, then waits during the
// sign-in in the browser.
fn render_sign_in(sign_in app.SignIn) string {
	label := sign_in.provider.label()
	mut out := '<section class="page"><header class="bar"><h1>${i18n.tr('Sign in with {0}', label)}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>${i18n.tr('Cancel')}</button>'
	if sign_in.is_waiting {
		return out +
			'</header><div class="settings form" id="sign_in_wait" data-scroll><p role="status">${i18n.tr('Finish signing in from your browser, then come back here.')}</p><p class="muted">${i18n.tr('The page did not open, or you closed it? Cancel, then start again.')}</p></div></section>'
	}
	out += '<button class="btn primary" data-event="btn_sign_in" data-submit>${i18n.tr('Continue')}</button></header><div class="settings form" id="sign_in_setup" data-scroll>'
	out += '<p>${i18n.tr('{0} requires every application to be registered. You only need to do this once.', label)}</p>'
	out += '<ol>' + setup_steps(sign_in.provider).map('<li>${it}</li>').join('') + '</ol>'
	out += markup.field(
		name:      'account_client_id'
		label:     i18n.tr('Client ID')
		value:     sign_in.client_id
		autofocus: true
	)
	if sign_in.provider == .google {
		// No name attribute: the script only sends it with "Continue".
		keep := if sign_in.client_id == '' { '' } else { i18n.tr('Empty: unchanged') }
		out += '<div class="field"><label for="account_password">${i18n.tr('Client secret')}</label><input id="account_password" type="password" placeholder="${keep}" data-keep></div>'
		out += '<p class="muted">${i18n.tr('The client secret is kept in the keyring of your system.')}</p>'
	}
	return out + '</div></section>'
}

fn setup_steps(provider domain.OAuthProvider) []string {
	return if provider == .google {
		[
			i18n.tr('On console.cloud.google.com, create a project and enable "Gmail API" and "CalDAV API".'),
			i18n.tr('In "Google Auth Platform", choose the "External" type and add your address to the test users.'),
			i18n.tr('Create an OAuth client of type "Desktop app", then copy its client ID and client secret.'),
			i18n.tr('As long as the project stays in "Testing", Google asks you to sign in again every 7 days. "Publish app" removes this limit.'),
		]
	} else {
		[
			i18n.tr('On entra.microsoft.com, open "App registrations" and create one, open to work and personal accounts.'),
			i18n.tr('In "Authentication", add the "Mobile and desktop applications" platform with the address http://localhost.'),
			i18n.tr('Copy the "Application (client) ID". No client secret is needed.'),
		]
	}
}

fn render_sign_in_choice() string {
	return '<fieldset><legend>${i18n.tr('Gmail or Outlook')}</legend><p class="muted">${i18n.tr('No password: you sign in from your browser.')}</p><div class="choices"><button class="btn" data-event="sign_in_google">${i18n.tr('Sign in with {0}', 'Google')}</button><button class="btn" data-event="sign_in_microsoft">${i18n.tr('Sign in with {0}', 'Microsoft')}</button></div></fieldset>'
}

// render_provider_account edits an account connected through a provider, whose
// servers are already known.
fn render_provider_account(form domain.AccountForm) string {
	mut out := '<section class="page"><header class="bar"><h1>${i18n.tr('Edit the account')}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>${i18n.tr('Cancel')}</button>'
	out += '<button class="btn primary" data-event="btn_save_account" data-submit>${i18n.tr('Save')}</button></header><div class="settings form" id="account_editor" data-scroll>'
	out += markup.field(
		name:      'account_name'
		label:     i18n.tr('Display name')
		value:     form.name
		autofocus: true
	)
	out += render_signature(form.signature)
	out += '<fieldset><legend>${i18n.tr('Sign-in')}</legend><p>${i18n.tr('{0}, signed in with {1}.', markup.esc(form.email), form.provider.label())}</p>'
	if form.provider == .microsoft && form.caldav_url == '' {
		out += '<p>${i18n.tr('Sign in again to add your Outlook calendars and contacts. Mail works without it.')}</p>'
	}
	return out +
		'<div class="choices"><button class="btn" data-event="reconnect_${markup.esc(form.id)}">${i18n.tr('Sign in again')}</button></div></fieldset></div></section>'
}

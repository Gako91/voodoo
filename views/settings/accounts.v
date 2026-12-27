module settings

import app
import domain
import views.markup

// render_settings réunit les réglages, ou le formulaire d'ajout de compte.
pub fn render_settings(state app.AppState) string {
	if sign_in := state.sign_in {
		return render_sign_in(sign_in)
	}
	if state.adding_account {
		return render_account_form(state.account_form)
	}
	return '<section class="page"><header class="bar"><h1>Paramètres</h1></header><div class="settings" id="settings" data-scroll>' +
		render_accounts_settings(state.accounts) + render_preferences(state) +
		'</div></section>'
}

pub fn render_accounts_settings(accounts []domain.Account) string {
	mut out := '<section><header><h2>Comptes</h2><button class="btn" data-event="btn_add_account">${markup.icon('plus')}<span>Ajouter</span></button></header>'
	if accounts.len == 0 {
		return out +
			'<p class="muted">Ajoutez un compte pour recevoir et envoyer du courrier.</p></section>'
	}
	out += '<div class="rows">'
	for acc in accounts {
		name := if acc.name == '' { acc.email_address } else { acc.name }
		usage := if acc.incoming.host == '' { 'envoi seulement' } else { 'réception et envoi' }
		out += '<div class="row">${markup.avatar(acc.email_address)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(acc.email_address)} · ${usage}</span></div>'
		out += '<button class="btn" data-event="edit_account_${markup.esc(acc.id)}">Modifier</button>'
		out += '<button class="btn quiet danger" data-event="delete_account_${markup.esc(acc.id)}" data-confirm="Supprimer ce compte et ses identifiants ?">Supprimer</button></div>'
	}
	return out + '</div></section>'
}

fn render_server(title string, hint string, prefix string, host string, port string, security string, example string) string {
	mut out := '<fieldset><legend>${title}</legend>'
	if hint != '' {
		out += '<p class="muted">${hint}</p>'
	}
	out += markup.field(name: '${prefix}host', label: 'Serveur', value: host, placeholder: example)
	out += '<div class="pair"><div class="field"><label for="${prefix}security">Sécurité</label><select id="${prefix}security" name="${prefix}security">'
	for value, label in {
		'ssl_tls':  'SSL/TLS'
		'starttls': 'STARTTLS'
	} {
		selected := if value == security { ' selected' } else { '' }
		out += '<option value="${value}"${selected}>${label}</option>'
	}
	return out + '</select></div>' +
		markup.field(name: '${prefix}port', label: 'Port', value: port) + '</div></fieldset>'
}

fn render_signature(signature string) string {
	return '<fieldset><legend>Signature</legend><p class="muted">Ajoutée à la fin de vos nouveaux messages, et avant la citation dans une réponse ou un transfert.</p>' +
		markup.textarea('account_signature', 'Texte', signature) + '</fieldset>'
}

pub fn render_account_form(form domain.AccountForm) string {
	if form.provider != .none {
		return render_provider_account(form)
	}
	is_new := form.id == ''
	title := if is_new { 'Nouveau compte' } else { 'Modifier le compte' }
	mut out := '<section class="page"><header class="bar"><h1>${title}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>Annuler</button>'
	out += '<button class="btn primary" data-event="btn_save_account" data-submit>Enregistrer</button></header><div class="settings form" id="account_editor" data-scroll>'
	if is_new {
		out += render_sign_in_choice()
	}
	out += '<div class="pair">' +
		markup.field(name: 'account_name', label: 'Nom affiché', value: form.name, autofocus: true)
	out += markup.field(name: 'account_email', label: 'Adresse e-mail', value: form.email) + '</div>'
	out += '<div class="pair">' +
		markup.field(
			name:        'account_username'
			label:       'Identifiant'
			value:       form.username
			placeholder: "Si différent de l'adresse"
		)
	// Sans attribut name : le script ne l'envoie qu'à l'enregistrement.
	keep := if is_new { '' } else { 'Vide : inchangé' }
	out += '<div class="field"><label for="account_password">Mot de passe</label><input id="account_password" type="password" placeholder="${keep}" data-keep></div></div>'
	out += '<p class="muted">Le mot de passe est gardé dans le trousseau de votre système.</p>'
	out += render_signature(form.signature)
	out += '<div class="pair servers">'
	out += render_server('Réception (IMAP)', "Laissez vide pour un compte d'envoi seulement.", 'account_imap_',
		form.imap_host, form.imap_port, form.imap_security, 'imap.exemple.fr')
	out += render_server('Envoi (SMTP)', '', 'account_', form.host, form.port, form.security, 'smtp.exemple.fr')
	out += '</div><fieldset><legend>Agenda (CalDAV)</legend><p class="muted">Facultatif. Utilise l\'identifiant et le mot de passe ci-dessus.</p>'
	out += markup.field(
		name:        'account_caldav_url'
		label:       'Adresse'
		value:       form.caldav_url
		placeholder: 'https://cloud.exemple.fr'
	)
	out += '</fieldset><fieldset><legend>Contacts (CardDAV)</legend><p class="muted">Facultatif, en lecture seule. Souvent la même adresse que l\'agenda.</p>'
	out += markup.field(
		name:        'account_carddav_url'
		label:       'Adresse'
		value:       form.carddav_url
		placeholder: 'https://cloud.exemple.fr'
	)
	return out + '</fieldset></div></section>'
}

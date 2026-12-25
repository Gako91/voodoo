module settings

import app
import domain
import views.markup

// render_settings réunit les réglages, ou le formulaire d'ajout de compte.
pub fn render_settings(state app.AppState) string {
	mut out := '<section class="settings" id="settings" data-scroll>'
	if state.adding_account {
		return out + render_account_form(state.account_form) + '</section>'
	}
	out += '<h1>Paramètres</h1>'
	out += render_accounts_settings(state.accounts)
	return out + render_preferences(state.theme) + '</section>'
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
		out += '<div class="row">${markup.avatar(name)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(acc.email_address)} · ${usage}</span></div>'
		out += '<button class="btn" data-event="edit_account_${markup.esc(acc.id)}">Modifier</button>'
		out += '<button class="btn quiet danger" data-event="delete_account_${markup.esc(acc.id)}" data-confirm="Supprimer ce compte et son mot de passe ?">Supprimer</button></div>'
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

pub fn render_account_form(form domain.AccountForm) string {
	is_new := form.id == ''
	title := if is_new { 'Nouveau compte' } else { 'Modifier le compte' }
	mut out := '<div class="form"><header><h1>${title}</h1></header>'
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
	out += render_server('Réception (IMAP)', "Laissez vide pour un compte d'envoi seulement.", 'account_imap_',
		form.imap_host, form.imap_port, form.imap_security, 'imap.exemple.fr')
	out += render_server('Envoi (SMTP)', '', 'account_', form.host, form.port, form.security, 'smtp.exemple.fr')
	out += '<footer><button class="btn primary" data-event="btn_save_account" data-submit>Enregistrer</button>'
	return out +
		'<button class="btn quiet" data-event="btn_cancel_account" data-cancel>Annuler</button></footer></div>'
}

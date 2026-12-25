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
			'<p class="muted">Ajoutez un compte pour envoyer des messages.</p></section>'
	}
	out += '<div class="rows">'
	for acc in accounts {
		name := if acc.name == '' { acc.email_address } else { acc.name }
		out += '<div class="row">${markup.avatar(name)}<div><strong>${markup.esc(name)}</strong><span class="muted">${markup.esc(acc.email_address)} · ${markup.esc(acc.outgoing.host)}:${acc.outgoing.port}</span></div>'
		out += '<button class="btn quiet danger" data-event="delete_account_${markup.esc(acc.id)}" data-confirm="Supprimer ce compte et son mot de passe ?">Supprimer</button></div>'
	}
	return out + '</div></section>'
}

pub fn render_account_form(form domain.AccountForm) string {
	mut out := '<div class="form"><header><h1>Nouveau compte</h1></header>'
	out += '<div class="pair">' +
		markup.field(name: 'account_name', label: 'Nom affiché', value: form.name, autofocus: true)
	out += markup.field(name: 'account_email', label: 'Adresse e-mail', value: form.email) + '</div>'
	out += markup.field(name: 'account_host', label: 'Serveur SMTP', value: form.host, placeholder: 'smtp.exemple.fr')
	out += '<div class="pair"><div class="field"><label for="account_security">Sécurité</label><select id="account_security" name="account_security">'
	for value, label in {
		'ssl_tls':  'SSL/TLS'
		'starttls': 'STARTTLS'
	} {
		selected := if value == form.security { ' selected' } else { '' }
		out += '<option value="${value}"${selected}>${label}</option>'
	}
	out += '</select></div>' +
		markup.field(name: 'account_port', label: 'Port', value: form.port) + '</div>'
	out += '<div class="pair">' +
		markup.field(name: 'account_username', label: 'Identifiant', value: form.username, placeholder: "Si différent de l'adresse")
	// Sans attribut name : le script ne l'envoie qu'à l'enregistrement.
	out += '<div class="field"><label for="account_password">Mot de passe</label><input id="account_password" type="password" data-keep></div></div>'
	out += '<p class="muted">Le mot de passe est gardé dans le trousseau de votre système.</p>'
	out += '<footer><button class="btn primary" data-event="btn_save_account" data-submit>Enregistrer</button>'
	return out +
		'<button class="btn quiet" data-event="btn_cancel_account" data-cancel>Annuler</button></footer></div>'
}

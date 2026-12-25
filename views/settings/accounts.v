module settings

import domain
import views.markup

pub struct AccountsSettingsView {}

pub fn render_accounts_settings(accounts []domain.Account) string {
	mut out := '<section class="pane"><header><h1>⚙️  COMPTES ET SYNCHRONISATION</h1>'
	out += '<button class="btn primary" data-event="btn_add_account">+ Ajouter un compte</button></header>'

	default_accounts := [
		domain.Account{ name: 'Compte Principal', email_address: '[EMAIL]' },
	]

	acc_list := if accounts.len > 0 { accounts } else { default_accounts }

	for acc in acc_list {
		out += '<article class="card"><h2>${markup.esc(acc.name)} (${markup.esc(acc.email_address)})</h2></article>'
	}
	return out + '</section>'
}

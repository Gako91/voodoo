module app

import domain
import storage

pub fn (mut a App) reload_accounts() ! {
	mut repo := storage.new_account_repository(&a.db)
	a.state.accounts = repo.list_accounts()!
}

// add_account enregistre le compte et referme le formulaire.
pub fn (mut a App) add_account(account domain.Account) ! {
	mut repo := storage.new_account_repository(&a.db)
	repo.save_account(account)!
	a.reload_accounts()!
	a.close_account_form()
	a.state.set_success('Compte ajouté : ${account.email_address}')
}

pub fn (mut a App) remove_account(id string) ! {
	mut repo := storage.new_account_repository(&a.db)
	repo.delete_account(id)!
	a.reload_accounts()!
	if a.state.draft.account_id == id {
		a.state.draft.account_id = ''
	}
	a.state.set_success('Compte supprimé')
}

pub fn (mut a App) close_account_form() {
	a.state.adding_account = false
	a.state.account_form = domain.AccountForm{}
}

module app

import domain
import i18n
import storage

pub fn (mut a App) reload_accounts() ! {
	mut repo := storage.new_account_repository(&a.db)
	a.state.accounts = repo.list_accounts()!
}

pub fn (s AppState) account(id string) ?domain.Account {
	for account in s.accounts {
		if account.id == id {
			return account
		}
	}
	return none
}

fn (mut a App) edit_account(id string) {
	account := a.state.account(id) or { return }
	a.state.account_form = domain.new_account_form(account)
	a.state.adding_account = true
}

// save_account creates or replaces the account, then asks to receive its mail.
pub fn (mut a App) save_account(account domain.Account) ! {
	if old := a.state.account(account.id) {
		if !old.incoming.same_mailbox(account.incoming) {
			// Another mailbox: the local copy no longer makes sense.
			mut folders := storage.new_folder_repository(&a.db)
			folders.delete_account_mail(account.id)!
		}
		if old.caldav_url != account.caldav_url
			|| old.outgoing.username != account.outgoing.username {
			mut calendars := storage.new_calendar_repository(&a.db)
			calendars.delete_account_calendars(account.id)!
		}
		if old.contacts_url() != account.contacts_url()
			|| old.outgoing.username != account.outgoing.username {
			mut contacts := storage.new_contact_repository(&a.db)
			contacts.delete_account_contacts(account.id)!
		}
	}
	mut repo := storage.new_account_repository(&a.db)
	repo.save_account(account)!
	a.reload_accounts()!
	a.reload_folders()!
	a.close_account_form()
	a.request_sync()
	a.request_calendar_sync()
	a.state.set_success(i18n.tr('Account saved: {0}', account.email_address))
}

pub fn (mut a App) remove_account(id string) ! {
	mut folders := storage.new_folder_repository(&a.db)
	folders.delete_account_mail(id)!
	mut calendars := storage.new_calendar_repository(&a.db)
	calendars.delete_account_calendars(id)!
	mut contacts := storage.new_contact_repository(&a.db)
	contacts.delete_account_contacts(id)!
	mut repo := storage.new_account_repository(&a.db)
	repo.delete_account(id)!
	a.reload_accounts()!
	a.reload_folders()!
	if a.state.draft.account_id == id {
		a.state.draft.account_id = ''
		a.sign_draft()
	}
	if !a.state.receives_mail() {
		a.state.sync_error = ''
	}
	if !a.state.reads_online() {
		a.state.calendar_error = ''
	}
	a.state.set_success(i18n.tr('Account deleted'))
}

pub fn (mut a App) close_account_form() {
	a.state.adding_account = false
	a.state.account_form = domain.AccountForm{}
	a.state.sign_in = none
}

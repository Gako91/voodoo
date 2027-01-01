module app

import domain
import storage
import time

const start = time.new(year: 2026, month: 12, day: 1)

// receive stores `days` in the inbox of an account, one message per day listed.
fn receive(mut a App, account string, days []int, has_older bool) ! {
	inbox := domain.Folder{
		id:          '${account}/in'
		account_id:  account
		name:        'INBOX'
		folder_type: .inbox
		remote_path: 'INBOX'
	}
	mut emails := []domain.Email{}
	for day in days {
		emails << domain.Email{
			id:         '${account}/in#${day}'
			uid:        u32(day)
			account_id: account
			folder_id:  inbox.id
			subject:    '${account}${day}'
			date:       start.add_days(day)
		}
	}
	mut repo := storage.new_folder_repository(&a.db)
	repo.apply_snapshot(domain.AccountSnapshot{
		account_id: account
		folders:    [inbox]
		updates:    [
			domain.MailboxUpdate{
				folder_id:    inbox.id
				uid_validity: 1
				first_uid:    1
				flags:        days.map(domain.MessageFlags{ uid: u32(it) })
				emails:       emails
				has_older:    has_older
			},
		]
	})!
}

fn two_accounts() !App {
	mut a := new_application(':memory:')!
	for id in ['a', 'b'] {
		a.save_account(domain.Account{
			id:            id
			email_address: '${id}@x.fr'
			incoming:      domain.ServerConfig{
				host: 'imap.${id}.fr'
			}
		})!
	}
	receive(mut a, 'a', [5, 6, 9], true)!
	receive(mut a, 'b', [1, 2, 7, 8], false)!
	a.handle('refresh')
	a.handle('folder_${all_inboxes_id}')
	return a
}

fn test_common_list_stops_where_an_inbox_is_incomplete() {
	mut a := two_accounts()!
	defer {
		a.close()
	}
	// Before the 5th, some messages of "a" are still missing.
	assert a.state.emails.map(it.subject) == ['a9', 'b8', 'b7', 'a6', 'a5']
	assert a.state.can_load_more()
	a.state.sync_pending = false
	a.handle('btn_load_more')
	assert a.state.is_loading_older()
	requests := a.take_sync_requests()!
	assert requests.map(it.folder_id) == ['a/in', 'b/in']
	assert requests.all(it.load_older)

	receive(mut a, 'a', [3, 5, 6, 9], false)!
	a.finish_sync([], [])
	a.handle('refresh')
	assert a.state.emails.map(it.subject) == ['a9', 'b8', 'b7', 'a6', 'a5', 'a3', 'b2', 'b1']
	assert !a.state.can_load_more()
}

fn test_common_view_and_its_messages() {
	mut a := two_accounts()!
	defer {
		a.close()
	}
	a.handle('btn_compose')
	assert a.state.draft.account_id == ''
	a.handle('nav_mail')
	a.handle('email_b/in#8')
	assert a.state.opened_email?.account_id == 'b'
	a.handle('btn_compose')
	assert a.state.draft.account_id == 'b', 'the account of the open message'

	a.handle('show_mail_a/in#9')
	assert a.state.shows_all_inboxes() && a.state.selected_email_id == 'a/in#9'
	a.handle('folder_a/in')
	assert a.state.emails.all(it.account_id == 'a')
	a.handle('show_mail_')
	assert a.state.shows_all_inboxes(), 'messages of several accounts are announced'

	// Only one account remains: the common view no longer makes sense.
	a.remove_account('a')!
	a.handle('refresh')
	assert a.state.selected_folder_id == 'b/in'
}

fn test_common_view_is_remembered() {
	mut a := two_accounts()!
	defer {
		a.close()
	}
	assert a.db.get_setting(all_inboxes_setting)! == 'on'
	a.handle('folder_b/in')
	assert a.db.get_setting(all_inboxes_setting)! == 'off'
}

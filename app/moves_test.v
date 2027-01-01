module app

import domain
import time

const imap_server = domain.ServerConfig{
	host:     'imap.example.com'
	username: 'me@example.com'
}

fn folder(name string, kind domain.FolderType) domain.Folder {
	return domain.Folder{
		id:          'acc/${name}'
		account_id:  'acc'
		name:        name
		folder_type: kind
		remote_path: name
	}
}

// app_with_mail opens a mailbox with two messages in the inbox and one in the
// trash.
fn app_with_mail(folders []domain.Folder) !App {
	mut a := new_application(':memory:')!
	a.save_account(domain.Account{ id: 'acc', email_address: 'me@example.com', incoming: imap_server })!
	a.take_sync_requests()!
	mut updates := []domain.MailboxUpdate{}
	for f in folders {
		uids := match f.folder_type {
			.inbox { [u32(1), 2] }
			.trash { [u32(9)] }
			else { []u32{} }
		}
		updates << domain.MailboxUpdate{
			folder_id:    f.id
			uid_validity: 1
			first_uid:    1
			flags:        uids.map(domain.MessageFlags{ uid: it })
			emails:       uids.map(domain.Email{
				id:         '${f.id}#${it}'
				uid:        it
				account_id: 'acc'
				folder_id:  f.id
				date:       time.unix(1_700_000_000 + int(it))
				created_at: time.now()
			})
		}
	}
	a.finish_sync([
		domain.AccountSnapshot{ account_id: 'acc', source: imap_server, folders: folders, updates: updates },
	], [])
	a.handle('refresh')
	assert a.state.emails.len == 2
	return a
}

fn all_folders() []domain.Folder {
	return [folder('INBOX', .inbox), folder('Trash', .trash), folder('Projects', .custom)]
}

fn test_delete_moves_to_trash() {
	mut a := app_with_mail(all_folders())!
	a.handle('btn_delete_mail')
	assert a.state.moves.len == 0, 'no message is open'

	a.handle('email_acc/INBOX#2')
	a.handle('btn_delete_mail')
	assert a.state.emails.map(it.uid) == [u32(1)], 'hidden at once'
	assert a.state.opened_email == none
	requests := a.take_moves()
	assert requests.len == 1
	assert requests[0].is_read
	target := requests[0].target or { panic('expected the trash') }
	assert target.id == 'acc/Trash'

	// A request made during the batch waits for the next one.
	a.handle('email_acc/INBOX#1')
	a.handle('move_acc/Projects')
	assert a.take_moves().len == 0
	a.finish_moves(['acc/INBOX#2'], [])
	a.handle('refresh')
	assert a.state.emails.len == 0
	next := a.take_moves()
	assert next.map(it.email_id) == ['acc/INBOX#1']

	a.finish_moves(['acc/INBOX#1'], [])
	assert a.state.moves.len == 0
	a.state.sync_pending = false
	a.handle('folder_acc/Projects')
	assert a.state.sync_pending, 'the destination folder is read again'
}

fn test_refused_move_brings_the_message_back() {
	mut a := app_with_mail(all_folders())!
	a.handle('email_acc/INBOX#2')
	a.handle('btn_delete_mail')
	a.take_moves()
	a.finish_moves([], ['refused'])
	assert a.state.status_message.contains('refused')
	a.handle('refresh')
	assert a.state.emails.len == 2
	assert !a.state.wants_move()
}

fn test_only_trash_deletes_forever() {
	mut a := app_with_mail(all_folders())!
	a.handle('folder_acc/Trash')
	a.handle('email_acc/Trash#9')
	a.handle('btn_delete_mail')
	assert a.take_moves()[0].target == none

	// Without a trash folder, there is nowhere to move it.
	mut b := app_with_mail([folder('INBOX', .inbox)])!
	b.handle('email_acc/INBOX#1')
	b.handle('btn_delete_mail')
	assert b.take_moves()[0].target == none
}

fn test_move_to_an_invalid_folder_is_refused() {
	mut a := app_with_mail(all_folders())!
	a.handle('email_acc/INBOX#1')
	for id in ['acc/INBOX', 'other/Folder'] {
		a.handle('move_${id}')
		assert a.state.moves.len == 0
		assert a.state.status_kind == .error
	}
}

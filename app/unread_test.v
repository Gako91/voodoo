module app

import domain
import storage

const server = domain.ServerConfig{
	host: 'imap.a.fr'
}

fn box(name string, kind domain.FolderType) domain.Folder {
	return domain.Folder{
		id:          'a/${name}'
		account_id:  'a'
		name:        name
		remote_path: name
		folder_type: kind
	}
}

fn message(folder_name string, uid int, message_id string, is_read bool) domain.Email {
	return domain.Email{
		id:         'a/${folder_name}#${uid}'
		uid:        u32(uid)
		account_id: 'a'
		folder_id:  'a/${folder_name}'
		message_id: message_id
		is_read:    is_read
	}
}

fn listed(a App) []string {
	return a.state.emails.map(it.id).sorted()
}

fn unread_app(folders []domain.Folder, emails []domain.Email) !App {
	mut a := new_application(':memory:')!
	a.save_account(domain.Account{ id: 'a', email_address: 'a@x.fr', incoming: server })!
	a.save_account(domain.Account{ id: 'b', email_address: 'b@x.fr' })!
	mut updates := []domain.MailboxUpdate{}
	for f in folders {
		own := emails.filter(it.folder_id == f.id)
		updates << domain.MailboxUpdate{
			folder_id:    f.id
			uid_validity: 1
			first_uid:    1
			flags:        own.map(domain.MessageFlags{ uid: it.uid, is_read: it.is_read })
			emails:       own
		}
	}
	mut repo := storage.new_folder_repository(&a.db)
	repo.apply_snapshot(domain.AccountSnapshot{ account_id: 'a', folders: folders, updates: updates })!
	repo.save_folder(domain.Folder{ id: 'b/in', account_id: 'b', folder_type: .inbox })!
	mut mails := storage.new_mail_repository(&a.db)
	mails.save_email(domain.Email{ id: 'b/in#1', uid: 1, account_id: 'b', folder_id: 'b/in' })!
	a.handle('refresh')
	a.handle('folder_a/in')
	a.state.sync_pending = false
	return a
}

fn plain_app() !App {
	return unread_app([box('in', .inbox), box('personal', .custom), box('trash', .trash),
		box('spam', .spam)], [message('in', 1, '<1>', false), message('in', 2, '<2>', true),
		message('personal', 3, '<1>', false), message('trash', 4, '<4>', false),
		message('spam', 5, '<5>', false)])
}

fn test_unread_of_one_account_only() {
	mut a := plain_app()!
	defer {
		a.close()
	}
	a.handle('btn_unread')
	// Outside Gmail, two copies are indeed two messages to read.
	assert listed(a) == ['a/in#1', 'a/personal#3']
	assert !a.state.can_load_more()

	// An open message stays in view until the next refresh.
	a.handle('email_a/in#1')
	assert listed(a) == ['a/in#1', 'a/personal#3']
	a.handle('email_a/personal#3')
	a.handle('btn_sync')
	assert listed(a) == ['a/personal#3'], 'the open message stays in the list'
	a.handle('folder_a/in')
	assert !a.state.unread_only && !a.state.wants_server_search()
	assert listed(a) == ['a/in#1', 'a/in#2']
	a.handle('btn_unread')
	assert listed(a) == []
}

fn test_server_adds_what_was_not_received() {
	mut a := plain_app()!
	defer {
		a.close()
	}
	a.handle('btn_unread')
	job := a.take_search()!
	assert job.requests.map(it.account.id) == ['a']
	assert job.requests[0].query.is_unread

	// Read during the search, the message must not turn back to unread.
	a.handle('email_a/in#1')
	assert !a.state.wants_mark(), 'the server is told after the search'
	a.finish_search(job.number, [
		domain.FoundMail{
			account_id: 'a'
			source:     server
			has_more:   true
			mailboxes:  [
				domain.FoundMailbox{
					folder:       box('in', .inbox)
					uid_validity: 1
					checked:      [u32(1), 2]
					flags:        [domain.MessageFlags{ uid: 1 },
						domain.MessageFlags{ uid: 2, is_read: true }]
					emails:       [message('in', 9, '<9>', false)]
				},
				domain.FoundMailbox{
					folder:       box('personal', .custom)
					uid_validity: 1
					checked:      [u32(3)] // erased from the server
				},
			]
		},
	], [])
	a.handle('refresh')
	assert listed(a) == ['a/in#1', 'a/in#9']
	assert a.state.emails.filter(it.id == 'a/in#1')[0].is_read
	assert a.state.wants_mark()
	assert a.state.can_search_server(), 'the rest can be requested'
	assert a.take_marks()!.len == 1
	a.handle('btn_search_server')
	assert !a.state.wants_server_search(), 'not during a marking'
	a.finish_marks([], [])
	assert a.state.wants_server_search()

	// A search takes precedence over the list, which comes back afterwards.
	a.handle('find_quote')
	assert !a.state.shows_unread() && !a.state.wants_server_search()
	a.handle('btn_close_search')
	assert a.state.shows_unread() && a.state.wants_server_search()

	a.remove_account('a')!
	a.handle('refresh')
	assert !a.state.unread_only && a.state.server_search == .idle
	assert a.state.selected_folder_id == 'b/in'
}

fn test_gmail_copies_are_shown_once() {
	all := domain.Folder{
		...box('all', .custom)
		holds_all: true
	}
	starred := domain.Folder{
		...box('starred', .custom)
		is_view: true
	}
	mut a := unread_app([box('in', .inbox), box('label', .custom), all, starred], [
		message('in', 1, '<1>', false),
		message('label', 1, '<1>', false),
		message('all', 1, '<1>', false),
		message('starred', 1, '<1>', false),
		message('label', 2, '<2>', false),
		message('all', 2, '<2>', false),
		message('all', 3, '<3>', false),
		message('in', 4, '', false),
	])!
	defer {
		a.close()
	}
	a.handle('btn_unread')
	assert listed(a) == ['a/all#3', 'a/in#1', 'a/in#4', 'a/label#2']
	a.handle('email_a/in#1')
	assert listed(a) == ['a/all#3', 'a/in#1', 'a/in#4', 'a/label#2'], 'its copies do not replace it'
	a.handle('btn_unread')
	assert listed(a) == ['a/all#3', 'a/in#4', 'a/label#2']
}

module storage

import domain
import time

fn test_mail_repo_save_list_and_read_tracking() {
	mut db := open_database(':memory:')!
	defer {
		db.close()
	}
	mut folders := new_folder_repository(&db)
	folder := domain.Folder{
		id:          'acc/INBOX'
		account_id:  'acc'
		name:        'INBOX'
		folder_type: .inbox
		remote_path: 'INBOX'
	}
	folders.save_folder(folder)!

	mut mails := new_mail_repository(&db)
	email := domain.Email{
		id:         'acc/INBOX#1'
		uid:        1
		account_id: 'acc'
		folder_id:  folder.id
		subject:    'Bonjour'
		from:       domain.EmailAddress{
			name:    'Alice'
			address: 'alice@example.com'
		}
		body_text:  'a'.repeat(500)
		body_html:  '<p>Bonjour</p>'
		date:       time.unix(1_700_000_000)
		created_at: time.now()
	}
	mails.save_email(email)!

	listed := mails.list_emails(folder.id)!
	assert listed.len == 1
	assert listed[0].body_text.len == preview_length
	assert listed[0].body_html == ''

	full := mails.get_email_by_id(email.id)!
	assert full.body_text.len == 500
	assert full.body_html == '<p>Bonjour</p>'

	assert mails.unread_counts()![folder.id] == 1
	assert mails.mark_read(email.id)!
	assert !mails.mark_read(email.id)!
	assert mails.unread_counts()!.len == 0

	unsent := mails.unsent_reads()!
	assert unsent.len == 1
	assert unsent[0].uids == [u32(1)]

	mails.reads_sent(domain.ReadMarks{
		folder: folder
		uids:   [u32(1)]
	})!
	assert mails.unsent_reads()!.len == 0
}

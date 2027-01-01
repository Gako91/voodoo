module app

import domain
import os

fn test_attach_check_and_detach() {
	dir := os.join_path(os.vtmp_dir(), 'voodoo_attachments_app_${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	small := os.join_path(dir, 'été.txt')
	big := os.join_path(dir, 'big.bin')
	os.write_file(small, 'abc')!
	os.write_file(big, '')!
	os.truncate(big, u64(domain.max_attachments_bytes))!

	mut a := new_application(':memory:')!
	form := domain.AccountForm{
		email: 'me@example.com'
		host:  'smtp.example.com'
	}
	a.save_account(form.apply(domain.Account{ id: 'acc' })!)!
	a.attach_files([small])!
	assert a.state.draft.attachments.len == 0, 'no message is open'
	a.handle('btn_compose')
	a.attach_files([small, small])!
	assert a.state.draft.attachments.map(it.filename) == ['été.txt']
	assert a.state.draft.attachments[0].size_bytes == 3
	assert !a.state.draft.is_empty(), 'a file alone makes a draft'
	for bad in [big, dir, os.join_path(dir, 'missing')] {
		if _ := a.attach_files([bad]) {
			assert false, bad
		}
		assert a.state.draft.attachments.len == 1
	}

	a.state.draft.to = 'jean@example.com'
	os.rm(small)!
	a.handle('btn_send_mail')
	assert a.state.status_message.contains('not found')
	assert !a.state.is_busy
	os.write_file(small, 'abcdef')!
	a.handle('btn_send_mail')
	a.handle('detach_0')
	job := a.take_send_job() or { panic('expected a request') }
	email := job.draft.to_email(job.account)!
	assert email.attachments.len == 1, 'the message is frozen while it is being sent'
	assert email.attachments[0].size_bytes == 6
	a.finish_send('outage')
	a.handle('detach_0')
	assert a.state.draft.attachments.len == 0
}

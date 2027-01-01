module app

import domain
import i18n
import storage

// take_marks hands over, per account, the reads to report to the server.
pub fn (mut a App) take_marks() ![]domain.MarkRequest {
	if !a.state.wants_mark() {
		return []
	}
	a.state.mark_pending = false
	mut mails := storage.new_mail_repository(&a.db)
	marks := mails.unsent_reads()!
	mut requests := []domain.MarkRequest{}
	for account in a.state.accounts {
		own := marks.filter(it.folder.account_id == account.id)
		if account.incoming.host != '' && own.len > 0 {
			requests << domain.MarkRequest{
				account: account
				marks:   own
			}
		}
	}
	a.state.is_marking = requests.len > 0
	return requests
}

// finish_marks records what the server accepted. The rest will be tried again after
// the next sync; a repeated failure is announced only once.
pub fn (mut a App) finish_marks(sent []domain.ReadMarks, errors []string) {
	a.state.is_marking = false
	mut failures := errors.clone()
	mut mails := storage.new_mail_repository(&a.db)
	for marks in sent {
		mails.reads_sent(marks) or { failures << err.msg() }
	}
	if failures.len > 0 && !a.state.mark_failed {
		a.state.set_error(i18n.tr('Read status not sent to the server, will try again later: {0}',
			failures.join(' · ')))
	}
	a.state.mark_failed = failures.len > 0
}

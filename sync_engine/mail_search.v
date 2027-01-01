module sync_engine

import domain
import i18n
import protocols.imap

// Messages read per search: at most per folder, and for the whole account.
const max_found_per_folder = 50
const max_found = 200

// SearchRequest describes a search to run on an account's server.
pub struct SearchRequest {
pub:
	account     domain.Account
	query       domain.MailQuery
	known       map[string]domain.KnownMailbox
	message_ids map[string]bool // messages the account already has
}

// search_mail searches the account's folders, without touching the database.
// `stopped` is checked between folders; what was already found is then returned.
pub fn search_mail(request SearchRequest, mut client imap.ImapClient, stopped fn () bool) !domain.FoundMail {
	mut folders := client.fetch_folders(request.account.id)!.filter(request.query.searches(it))
	// A folder that holds everything comes last: its copies are known by then.
	mut last := folders.filter(it.holds_all)
	folders = folders.filter(!it.holds_all)
	folders << last
	mut seen := request.message_ids.clone()
	mut mailboxes := []domain.FoundMailbox{}
	mut failures := []string{}
	mut left := max_found
	mut has_more := false
	for folder in folders {
		if stopped() {
			break
		}
		limit := int_min(left, max_found_per_folder)
		found := client.search_mailbox(folder, request.query, request.known[folder.id], limit,
			seen) or {
			if !client.is_connected() {
				return err
			}
			failures << i18n.tr('{0}: {1}', folder.name, err.str())
			continue
		}
		for email in found.emails {
			seen[email.message_id] = true
		}
		left -= found.emails.len
		has_more = has_more || found.has_more
		mailboxes << found
	}
	return domain.FoundMail{
		account_id: request.account.id
		source:     request.account.incoming
		mailboxes:  mailboxes
		has_more:   has_more
		failures:   failures
	}
}

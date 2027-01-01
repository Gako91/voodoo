module domain

// search_words splits a search; a lone sign is not a word.
pub fn search_words(text string) []string {
	mut words := []string{}
	for word in text.bytes().map(if it < 32 || it == 127 { u8(` `) } else { it }).bytestr().fields() {
		if word.bytes().any(it.is_alnum() || it >= 128) && word !in words {
			words << word
		}
	}
	return words
}

// MailQuery describes what to look for: words, or unread messages.
pub struct MailQuery {
pub:
	words     []string
	is_unread bool
}

// searches tells whether to go through this folder: nobody is waiting for unread
// messages in trash, junk or drafts.
pub fn (q MailQuery) searches(folder Folder) bool {
	return !folder.is_view && (!q.is_unread || folder.folder_type !in [.trash, .spam, .drafts])
}

// FoundMailbox is what a search on the server tells about a folder.
pub struct FoundMailbox {
pub:
	folder       Folder
	uid_validity u32
	checked      []u32 // messages already known, whose state was read again
	flags        []MessageFlags
	emails       []Email // found, not known yet
	matches      []u32   // all those the server found that are in Voodoo
	has_more     bool    // more results remain to be read
}

pub struct FoundMail {
pub:
	account_id string
	source     ServerConfig
	mailboxes  []FoundMailbox
	has_more   bool
	failures   []string
}

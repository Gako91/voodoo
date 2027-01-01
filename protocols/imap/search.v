module imap

import arrays
import domain
import i18n
import protocols.netimap

// Searching message bodies without an index can take the server some time.
pub const search_timeout = 2 * network_timeout
// Messages whose identity is compared at once in a folder of copies.
const copies_per_batch = 200
const min_fragment = 3
// Some servers would refuse a longer command.
const uids_per_command = 500
const accents = {
	`à`: 'a'
	`â`: 'a'
	`ä`: 'a'
	`á`: 'a'
	`ã`: 'a'
	`å`: 'a'
	`ç`: 'c'
	`é`: 'e'
	`è`: 'e'
	`ê`: 'e'
	`ë`: 'e'
	`í`: 'i'
	`ì`: 'i'
	`î`: 'i'
	`ï`: 'i'
	`ñ`: 'n'
	`ó`: 'o'
	`ò`: 'o'
	`ô`: 'o'
	`ö`: 'o'
	`õ`: 'o'
	`ú`: 'u'
	`ù`: 'u'
	`û`: 'u'
	`ü`: 'u'
	`ÿ`: 'y'
	`œ`: 'oe'
	`æ`: 'ae'
}

// search_mailbox searches for the messages matching `query`, then reads the
// `limit` most recent ones that `known` does not contain. `seen` gives the
// Message-IDs the account already knows, to skip copies in a folder that holds all.
pub fn (mut c ImapClient) search_mailbox(folder domain.Folder, query domain.MailQuery, known domain.KnownMailbox, limit int, seen map[string]bool) !domain.FoundMailbox {
	box := c.session.examine_mailbox(folder.remote_path)!
	is_known := box.uid_validity == known.uid_validity
	mut have := map[u32]bool{}
	if is_known {
		for uid in known.uids {
			have[uid] = true
		}
		for uid in known.apart {
			have[uid] = true
		}
	}
	// Syncing does not follow the messages set apart: their state is read again
	// here. For unread ones, the state of the others matters too: their folder may
	// not have been opened for a long time.
	mut checked := []u32{}
	if is_known {
		checked << known.apart
		if query.is_unread {
			checked << known.uids
		}
	}
	if box.exists == 0 {
		return domain.FoundMailbox{
			folder:       folder
			uid_validity: box.uid_validity
			checked:      checked
		}
	}
	mut uids, is_exact := if query.is_unread {
		c.session.uid_search('UNSEEN')!.numbers()!, true
	} else {
		c.search_words(query.words)!
	}
	uids.sort(a > b)
	mut flags := []domain.MessageFlags{}
	for batch in arrays.chunk(checked, uids_per_command) {
		flags << read_flags(c.session.uid_fetch(netimap.seq_set(batch), '(UID FLAGS)')!)
	}
	mut missing := uids.filter(it !in have)
	mut has_more := missing.len > limit
	if folder.holds_all {
		missing, has_more = c.without_copies(missing, limit, seen)!
	} else if has_more {
		missing.trim(limit)
	}
	mut emails := []domain.Email{}
	for batch in arrays.chunk(missing, messages_per_batch) {
		emails << c.fetch_emails(folder, batch, false)!
	}
	return domain.FoundMailbox{
		folder:       folder
		uid_validity: box.uid_validity
		checked:      checked
		flags:        flags
		emails:       emails
		// An approximate search proves nothing: the received text will decide.
		matches:      if is_exact { uids.filter(it in have || it in missing) } else { []u32{} }
		has_more:     has_more
	}
}

// without_copies keeps, among `uids`, the first `limit` messages that the account
// does not already have in another folder.
fn (mut c ImapClient) without_copies(uids []u32, limit int, seen map[string]bool) !([]u32, bool) {
	mut kept := []u32{}
	for batch in arrays.chunk(uids, copies_per_batch) {
		mut copies := map[u32]bool{}
		for m in c.session.uid_fetch(netimap.seq_set(batch), '(UID ENVELOPE)')! {
			envelope := m.envelope or { continue }
			copies[m.uid] = envelope.message_id != '' && envelope.message_id in seen
		}
		for uid in batch {
			if copies[uid] {
				continue
			}
			if kept.len == limit {
				return kept, true
			}
			kept << uid
		}
	}
	return kept, false
}

// search_words returns the UIDs found, and whether the search was exact. Exchange
// only accepts ASCII: accented words are then searched without their accents.
fn (mut c ImapClient) search_words(words []string) !([]u32, bool) {
	if !c.ascii_search && !words.all(it.is_ascii()) {
		text, literals := exact_search(words)
		if found := c.session.uid_search_literals(text, literals) {
			return found.numbers()!, true
		} else {
			message := err.msg().to_lower()
			if !message.starts_with('imap: no ') && !message.starts_with('imap: bad ') {
				return err
			}
			c.ascii_search = true
		}
	}
	criteria := ascii_search(words)
	if criteria == '' {
		return error(i18n.tr('this server cannot search for these characters'))
	}
	return c.session.uid_search(criteria)!.numbers()!, words.all(it.is_ascii())
}

// exact_search builds the command around its "literals", the only form that
// accepts accented characters.
fn exact_search(words []string) ([]string, [][]u8) {
	mut text := ['CHARSET UTF-8']
	mut literals := [][]u8{}
	for word in words {
		if word.is_ascii() {
			text[text.len - 1] += ' ' + word_keys([word])
		} else {
			// TEXT avoids one round trip per field.
			text[text.len - 1] += ' TEXT '
			literals << word.bytes()
			text << ''
		}
	}
	return text, literals
}

fn ascii_search(words []string) string {
	mut keys := []string{}
	for word in words {
		if word.is_ascii() {
			keys << word_keys([word])
			continue
		}
		mut forms := []string{}
		for form in [without_accents(word), longest_ascii(word)] {
			if form.is_ascii() && form.len >= min_fragment && form !in forms {
				forms << form
			}
		}
		if forms.len > 0 {
			keys << word_keys(forms)
		}
	}
	return keys.join(' ')
}

// word_keys searches for one of the forms in the fields that Voodoo also indexes.
// TEXT would also match the technical headers, present in every message.
fn word_keys(forms []string) string {
	mut keys := []string{}
	for form in forms {
		quoted := '"' + form.replace_each(['\\', '\\\\', '"', '\\"']) + '"'
		for field in ['SUBJECT', 'FROM', 'TO', 'CC', 'BODY'] {
			keys << '${field} ${quoted}'
		}
	}
	return 'OR '.repeat(keys.len - 1) + keys[0] + ' ' + keys[1..].join(' ')
}

fn without_accents(word string) string {
	mut out := ''
	for letter in word.to_lower().runes() {
		lower := letter.to_lower()
		out += accents[lower] or { lower.str() }
	}
	return out
}

fn longest_ascii(word string) string {
	mut longest := ''
	mut current := ''
	for letter in word.runes() {
		current = if int(letter) < 128 { current + letter.str() } else { '' }
		if current.len > longest.len {
			longest = current
		}
	}
	return longest
}

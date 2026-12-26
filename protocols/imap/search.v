module imap

import arrays
import domain
import protocols.netimap

// Un corps de message cherché sans index peut demander du temps au serveur.
pub const search_timeout = 2 * network_timeout
// Messages dont l'identité est comparée d'un coup dans un dossier de copies.
const copies_per_batch = 200
const min_fragment = 3
// Une commande plus longue serait refusée par certains serveurs.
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

// search_mailbox cherche les messages qui répondent à `query`, puis lit les
// `limit` plus récents que `known` ne contient pas. `seen` donne les Message-ID
// déjà connus du compte, pour écarter les copies d'un dossier qui réunit tout.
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
	// La réception ne suit pas les messages mis à part : leur état est relu ici.
	// Pour les non lus, celui des autres compte aussi : leur dossier n'a pas
	// forcément été ouvert depuis longtemps.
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
		// Une recherche approchée ne prouve rien : le texte reçu décidera.
		matches:      if is_exact { uids.filter(it in have || it in missing) } else { []u32{} }
		has_more:     has_more
	}
}

// without_copies garde, parmi `uids`, les `limit` premiers messages que le compte
// n'a pas déjà dans un autre dossier.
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

// search_words renvoie les UID trouvés, et si la recherche était exacte. Exchange
// n'accepte que l'ASCII : les mots accentués y sont alors cherchés sans accents.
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
		return error('ce serveur ne sait pas chercher ces caractères')
	}
	return c.session.uid_search(criteria)!.numbers()!, words.all(it.is_ascii())
}

// exact_search compose la commande autour de ses « littéraux », seule forme qui
// accepte des caractères accentués.
fn exact_search(words []string) ([]string, [][]u8) {
	mut text := ['CHARSET UTF-8']
	mut literals := [][]u8{}
	for word in words {
		if word.is_ascii() {
			text[text.len - 1] += ' ' + word_keys([word])
		} else {
			// TEXT évite un aller-retour par champ.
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

// word_keys cherche une des formes dans les champs que Voodoo indexe aussi. TEXT
// trouverait en plus les en-têtes techniques, présents dans tous les messages.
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

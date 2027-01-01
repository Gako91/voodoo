module imap

import arrays
import i18n
import protocols.netimap
import protocols.mime
import protocols.tls
import protocols.wire
import time
import domain

pub const network_timeout = 30 * time.second
// Beyond this, the text is truncated: a readable email is much shorter.
const chunk_bytes = 512 * 1024
const max_text_bytes = 256 * 1024
// New messages read per folder on each sync, and per command.
const max_new_messages = 200
const messages_per_batch = 50
// The layout of incoming messages is read ahead, unless there are many of them.
const max_prefetched = 20

// ImapClient reads a mailbox without changing it: folders are opened with
// EXAMINE and bodies read with BODY.PEEK. Only mark_read, save_sent and
// move_message write to the server.
pub struct ImapClient {
pub mut:
	config  domain.ServerConfig
	timeout time.Duration = network_timeout
mut:
	session &netimap.Client = unsafe { nil }
	// This server refused a UTF-8 search.
	ascii_search bool
}

pub fn new_imap_client(config domain.ServerConfig) ImapClient {
	return ImapClient{
		config: config
	}
}

// connect opens the session; `secret` is the password, or an OAuth2 token.
pub fn (mut c ImapClient) connect(secret string) ! {
	use_tls := c.config.security != .none
	uses_token := c.config.uses_token
	if uses_token && !use_tls {
		return error(i18n.tr('token not sent: the connection to this server is not encrypted'))
	}
	c.session = netimap.new_client(
		server:                 c.config.host
		port:                   c.config.port
		// net.imap does not know XOAUTH2: the session then opens without a username.
		username:               if uses_token { '' } else { c.config.username }
		password:               if uses_token { '' } else { secret }
		ssl:                    c.config.security == .ssl_tls
		starttls:               c.config.security == .starttls
		timeout:                c.timeout
		verify:                 if use_tls { tls.system_ca_bundle()! } else { '' }
		in_memory_verification: use_tls
	) or { return error(explain(err.msg(), c.config)) }
	if uses_token {
		c.session.command('AUTHENTICATE XOAUTH2 ${wire.xoauth2(c.config.username, secret)}') or {
			c.disconnect()
			message := err.msg().to_lower()
			// A refusal is announced by "+", which net.imap does not expect, or by "NO".
			if message.contains('asked to continue') || message.starts_with('imap: no ') {
				return wire.TokenRefused{}
			}
			return err
		}
	}
}

// explain rewords the most common connection failures.
fn explain(message string, config domain.ServerConfig) string {
	text := message.to_lower()
	if text.contains('dial_tcp') || text.contains('resolve') || text.contains('timed out') {
		return i18n.tr('server unreachable ({0}:{1})', config.host, config.port.str())
	}
	// The server answered "NO": when connecting, it is almost always LOGIN.
	if text.starts_with('imap: no ') {
		return i18n.tr('sign-in refused, check the username and password ({0})', message['imap: no '.len..])
	}
	return message
}

pub fn (mut c ImapClient) disconnect() {
	if c.session != unsafe { nil } {
		c.session.close() or {}
	}
}

// is_connected tells whether the session can still be used after an error.
pub fn (c &ImapClient) is_connected() bool {
	return c.session != unsafe { nil } && c.session.is_open
}

// fetch_folders lists the folders that can hold messages.
pub fn (mut c ImapClient) fetch_folders(account_id string) ![]domain.Folder {
	boxes := c.session.list_mailboxes('', '*')!
	mut folders := []domain.Folder{}
	mut taken := []domain.FolderType{}
	for box in boxes {
		attributes := box.attributes.map(it.to_lower())
		if '\\noselect' in attributes || '\\nonexistent' in attributes {
			continue
		}
		kind := folder_type(box.name, attributes)
		if kind != .custom {
			taken << kind
		}
		folders << domain.Folder{
			id:          '${account_id}/${box.name}'
			account_id:  account_id
			name:        display_name(box.name, box.delimiter)
			folder_type: kind
			remote_path: box.name
			holds_all:   '\\all' in attributes
			is_view:     '\\flagged' in attributes || '\\important' in attributes
		}
	}
	// Without a hint from the server, the folder's usual name decides.
	for mut folder in folders {
		kind := guess_type(folder.name)
		if folder.folder_type == .custom && kind !in taken {
			folder.folder_type = kind
			if kind != .custom {
				taken << kind
			}
		}
	}
	return folders
}

fn folder_type(name string, attributes []string) domain.FolderType {
	if name.to_upper() == 'INBOX' {
		return .inbox
	}
	for attribute in attributes {
		match attribute {
			'\\sent' { return .sent }
			'\\drafts' { return .drafts }
			'\\trash' { return .trash }
			'\\junk' { return .spam }
			'\\archive' { return .archive }
			else {}
		}
	}
	return .custom
}

fn guess_type(name string) domain.FolderType {
	return match name.to_lower() {
		'sent', 'sent items', 'sent messages', 'envoyés', 'éléments envoyés',
		'messages envoyés' {
			.sent
		}
		'drafts', 'brouillons' { .drafts }
		'trash', 'deleted items', 'deleted messages', 'corbeille', 'éléments supprimés' {
			.trash
		}
		'junk', 'spam', 'junk e-mail', 'indésirables', 'courrier indésirable' { .spam }
		'archive', 'archives' { .archive }
		else { .custom }
	}
}

// display_name removes the INBOX prefix that some servers impose.
fn display_name(path string, delimiter string) string {
	if delimiter == '' {
		return path
	}
	prefix := 'INBOX${delimiter}'
	name := if path.to_upper().starts_with(prefix) { path[prefix.len..] } else { path }
	return name.split(delimiter).join(' / ')
}

// fetch_mailbox reads the state of the folder's last `limit` messages and of all
// those in `known`, then the content of the messages still unknown.
// `older` also asks for that many messages preceding all of these.
pub fn (mut c ImapClient) fetch_mailbox(folder domain.Folder, known domain.KnownMailbox, limit int, older int) !domain.MailboxUpdate {
	box := c.session.examine_mailbox(folder.remote_path)!
	mut flags := []domain.MessageFlags{}
	mut first_uid := u32(1)
	mut have := map[u32]bool{}
	if box.uid_validity == known.uid_validity {
		for uid in known.uids {
			have[uid] = true
		}
	}
	if box.exists > 0 {
		first := if box.exists > u32(limit) { box.exists - u32(limit) + 1 } else { u32(1) }
		flags << read_flags(c.session.fetch(netimap.seq_range(first, box.exists), '(UID FLAGS)')!)
		if first > 1 && flags.len > 0 {
			first_uid = lowest(flags.map(it.uid))
			// Older messages may have been read or deleted elsewhere, and others
			// may have arrived between them and the latest ones.
			oldest := lowest(have.keys())
			if oldest > 0 && oldest < first_uid {
				between := netimap.seq_range(oldest, first_uid - 1)
				flags << read_flags(c.session.uid_fetch(between, '(UID FLAGS)')!)
				first_uid = oldest
			}
			// `flags` covers everything from first_uid on: the rest takes up
			// the folder's first positions.
			rest := int(box.exists) - flags.len
			if older > 0 && rest > 0 {
				start := if rest > older { rest - older + 1 } else { 1 }
				before := netimap.seq_range(u32(start), u32(rest))
				flags << read_flags(c.session.fetch(before, '(UID FLAGS)')!)
				first_uid = lowest(flags.map(it.uid))
			}
		}
	}
	mut emails := []domain.Email{}
	missing := flags.map(it.uid).filter(it !in have)
	prefetch := have.len > 0 && missing.len <= max_prefetched
	for uids in batches(missing) {
		emails << c.fetch_emails(folder, uids, prefetch)!
	}
	return domain.MailboxUpdate{
		folder_id:    folder.id
		uid_validity: box.uid_validity
		first_uid:    first_uid
		has_older:    int(box.exists) > flags.len
		flags:        flags
		emails:       emails
	}
}

fn read_flags(messages []netimap.Message) []domain.MessageFlags {
	return messages.filter(it.uid != 0).map(domain.MessageFlags{
		uid:        it.uid
		is_read:    has_flag(it.flags, '\\Seen')
		is_flagged: has_flag(it.flags, '\\Flagged')
	})
}

// lowest returns the smallest UID, or 0 if the list is empty.
fn lowest(uids []u32) u32 {
	mut found := u32(0)
	for uid in uids {
		if found == 0 || uid < found {
			found = uid
		}
	}
	return found
}

// batches splits up the messages to read, most recent first. After a long
// absence, the excess is left to the following syncs.
fn batches(missing []u32) [][]u32 {
	mut uids := missing.clone()
	uids.sort(a > b)
	if uids.len > max_new_messages {
		uids.trim(max_new_messages)
	}
	return arrays.chunk(uids, messages_per_batch)
}

fn has_flag(flags []string, name string) bool {
	return flags.any(it.to_lower() == name.to_lower())
}

fn (mut c ImapClient) fetch_emails(folder domain.Folder, uids []u32, with_html bool) ![]domain.Email {
	mut emails := []domain.Email{}
	mut parts := map[u32]TextPart{}
	mut by_section := map[string][]u32{}
	mut structures := map[u32]netimap.BodyStructure{}
	for m in c.session.uid_fetch(netimap.seq_set(uids), '(UID FLAGS INTERNALDATE ENVELOPE BODYSTRUCTURE)')! {
		if m.uid == 0 || m.uid !in uids {
			continue
		}
		mut email := domain.Email{
			id:         '${folder.id}#${m.uid}'
			uid:        m.uid
			account_id: folder.account_id
			folder_id:  folder.id
			is_read:    has_flag(m.flags, '\\Seen')
			is_flagged: has_flag(m.flags, '\\Flagged')
			is_draft:   has_flag(m.flags, '\\Draft')
			date:       m.internal_date.local()
			created_at: time.now()
		}
		if envelope := m.envelope {
			fill_envelope(mut email, envelope)
		}
		if structure := m.structure {
			content := inspect(structure)
			structures[m.uid] = structure
			email.attachments = content.attachments
			if part := content.text {
				parts[m.uid] = part
				by_section[part.section] << m.uid
			}
		}
		emails << email
	}
	// Messages with the same structure are requested together.
	mut texts := map[u32]string{}
	for section, group in by_section {
		for m in c.session.uid_fetch(netimap.seq_set(group), '(UID BODY.PEEK[${section}]<0.${max_text_bytes}>)')! {
			if m.uid in parts && m.sections.len > 0 {
				texts[m.uid] = parts[m.uid].decode(m.body())
			}
		}
	}
	for mut email in emails {
		email.body_text = texts[email.uid]
		if with_html && email.uid in structures {
			email.body_html = c.read_html(structures[email.uid], email.uid)!
			email.html_known = true
		}
	}
	return emails
}

// mark_read adds the "read" flag to the messages, and changes nothing else.
pub fn (mut c ImapClient) mark_read(marks domain.ReadMarks) ! {
	box := c.session.select_mailbox(marks.folder.remote_path)!
	if box.uid_validity != marks.folder.uid_validity {
		return error(i18n.tr('the folder has changed on the server, refresh it'))
	}
	if box.read_only {
		return error(i18n.tr('the folder is read-only'))
	}
	// By UID: net.imap's mark_seen refers to messages by their position, which
	// changes as soon as another one is deleted.
	c.session.uid_store(netimap.seq_set(marks.uids), '+FLAGS.SILENT', ['\\Seen'])!
}

// move_message moves a message, or deletes it permanently without a `target`.
pub fn (mut c ImapClient) move_message(request domain.MoveRequest) ! {
	box := c.session.select_mailbox(request.folder.remote_path)!
	if box.uid_validity != request.folder.uid_validity {
		return error(i18n.tr('the folder has changed on the server, refresh it'))
	}
	if box.read_only {
		return error(i18n.tr('the folder is read-only'))
	}
	set := netimap.seq_set([request.uid])
	can_move := request.target != none && c.session.supports('MOVE')!
	// EXPUNGE alone would also erase the messages marked by another program:
	// without UIDPLUS, it is better to change nothing.
	if !can_move && !c.session.supports('UIDPLUS')! {
		return error(i18n.tr('this server does not allow removing a single message'))
	}
	if target := request.target {
		if request.is_read {
			// The server may not have been told yet that it was read.
			c.session.uid_store(set, '+FLAGS.SILENT', ['\\Seen'])!
		}
		if can_move {
			c.session.uid_move(set, target.remote_path)!
			return
		}
		c.session.uid_copy(set, target.remote_path)!
	}
	c.session.uid_store(set, '+FLAGS.SILENT', ['\\Deleted'])!
	c.session.command('UID EXPUNGE ${request.uid}')!
}

// save_sent adds a message, already read, to the sent messages folder.
pub fn (mut c ImapClient) save_sent(message []u8) ! {
	for folder in c.fetch_folders('')! {
		if folder.folder_type == .sent {
			// Without a date, the server uses the time of the upload.
			c.session.append(folder.remote_path, ['\\Seen'], time.Time{}, message)!
			return
		}
	}
	return error(i18n.tr('no "Sent" folder on the server'))
}

// fetch_attachment reads an attachment in chunks, handed decoded to `sink`,
// and returns its name.
pub fn (mut c ImapClient) fetch_attachment(folder domain.Folder, uid u32, attachment domain.Attachment, sink fn ([]u8) !) !string {
	box := c.session.examine_mailbox(folder.remote_path)!
	if box.uid_validity != folder.uid_validity {
		return error(i18n.tr('the folder has changed on the server, refresh it'))
	}
	set := netimap.seq_set([uid])
	mut part := netimap.BodyStructure{}
	mut found := false
	for m in c.session.uid_fetch(set, '(UID BODYSTRUCTURE)')! {
		if structure := m.structure {
			if m.uid == uid {
				part = find_part(structure, attachment.id) or { break }
				found = true
			}
		}
	}
	if !found {
		return error(i18n.tr('this message is no longer on the server'))
	}
	section := if attachment.id == '' { '1' } else { attachment.id }
	mut name := attachment.filename
	if name == part.mime_type() {
		// Sometimes only Content-Disposition gives the name.
		headers := if attachment.id == '' { 'HEADER' } else { '${section}.MIME' }
		name = mime.filename(c.fetch_section(set, uid, headers, '')!)
		if name == '' {
			name = if part.mime_type() == 'message/rfc822' {
				'message.eml'
			} else {
				i18n.tr('attachment')
			}
		}
	}
	mut decoder := mime.new_stream_decoder(part.encoding)
	mut offset := u64(0)
	for {
		chunk := c.fetch_section(set, uid, section, '<${offset}.${chunk_bytes}>')!
		sink(decoder.write(chunk))!
		offset += u64(chunk.len)
		// The announced size is sometimes wrong: only an empty chunk proves the end.
		if chunk.len == 0 || (chunk.len < chunk_bytes && offset >= part.size) {
			break
		}
	}
	if offset == 0 && part.size > 0 {
		return error(i18n.tr('the server did not send the file'))
	}
	sink(decoder.finish())!
	return name
}

fn (mut c ImapClient) fetch_section(set netimap.SeqSet, uid u32, section string, span string) !string {
	for m in c.session.uid_fetch(set, '(UID BODY.PEEK[${section}]${span})')! {
		if m.uid == uid && m.sections.len > 0 {
			return m.body()
		}
	}
	return error(i18n.tr('this message is no longer on the server'))
}

fn fill_envelope(mut email domain.Email, e netimap.Envelope) {
	email.subject = mime.decode_header(e.subject)
	from := addresses(e.from)
	if from.len > 0 {
		email.from = from[0]
	}
	email.to = addresses(e.to)
	email.cc = addresses(e.cc)
	email.reply_to = addresses(e.reply_to)
	email.message_id = e.message_id
	email.in_reply_to = e.in_reply_to
	// An unreadable date gives way to the date of receipt.
	if sent := time.parse_rfc2822(e.date.trim_space()) {
		email.date = sent.local()
	}
}

fn addresses(list []netimap.Address) []domain.EmailAddress {
	mut out := []domain.EmailAddress{}
	for a in list {
		if a.addr() != '' {
			out << domain.EmailAddress{
				name:    mime.decode_header(a.name)
				address: a.addr()
			}
		}
	}
	return out
}

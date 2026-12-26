module imap

import arrays
import protocols.netimap
import protocols.mime
import protocols.tls
import protocols.wire
import time
import domain

pub const network_timeout = 30 * time.second
// Au-delà, le texte est tronqué : un e-mail lisible est bien plus court.
const chunk_bytes = 512 * 1024
const max_text_bytes = 256 * 1024
// Nouveaux messages lus par dossier à chaque réception, et par commande.
const max_new_messages = 200
const messages_per_batch = 50
// La mise en page des messages qui arrivent est lue d'avance, sauf s'ils sont nombreux.
const max_prefetched = 20

// ImapClient lit une boîte sans la modifier : les dossiers sont ouverts par
// EXAMINE et les corps lus par BODY.PEEK. Seuls mark_read, save_sent et
// move_message écrivent sur le serveur.
pub struct ImapClient {
pub mut:
	config  domain.ServerConfig
	timeout time.Duration = network_timeout
mut:
	session &netimap.Client = unsafe { nil }
	// Ce serveur a refusé une recherche en UTF-8.
	ascii_search bool
}

pub fn new_imap_client(config domain.ServerConfig) ImapClient {
	return ImapClient{
		config: config
	}
}

// connect ouvre la session ; `secret` est le mot de passe, ou un jeton OAuth2.
pub fn (mut c ImapClient) connect(secret string) ! {
	use_tls := c.config.security != .none
	uses_token := c.config.uses_token
	if uses_token && !use_tls {
		return error('jeton non envoyé : la connexion à ce serveur n’est pas chiffrée')
	}
	c.session = netimap.new_client(
		server:                 c.config.host
		port:                   c.config.port
		// net.imap ne connaît pas XOAUTH2 : la session s'ouvre alors sans identifiant.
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
			// Un refus est annoncé par « + », que net.imap n'attend pas, ou par « NO ».
			if message.contains('asked to continue') || message.starts_with('imap: no ') {
				return wire.TokenRefused{}
			}
			return err
		}
	}
}

// explain traduit les échecs de connexion les plus courants.
fn explain(message string, config domain.ServerConfig) string {
	text := message.to_lower()
	if text.contains('dial_tcp') || text.contains('resolve') || text.contains('timed out') {
		return 'serveur injoignable (${config.host}:${config.port})'
	}
	// Le serveur a répondu « NO » : à la connexion, c'est presque toujours LOGIN.
	if text.starts_with('imap: no ') {
		return "connexion refusée, vérifiez l'identifiant et le mot de passe (${message['imap: no '.len..]})"
	}
	return message
}

pub fn (mut c ImapClient) disconnect() {
	if c.session != unsafe { nil } {
		c.session.close() or {}
	}
}

// is_connected dit si la session peut encore servir après une erreur.
pub fn (c &ImapClient) is_connected() bool {
	return c.session != unsafe { nil } && c.session.is_open
}

// fetch_folders liste les dossiers qui peuvent contenir des messages.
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
	// Sans indication du serveur, le nom habituel du dossier fait foi.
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

// display_name retire le préfixe INBOX que certains serveurs imposent.
fn display_name(path string, delimiter string) string {
	if delimiter == '' {
		return path
	}
	prefix := 'INBOX${delimiter}'
	name := if path.to_upper().starts_with(prefix) { path[prefix.len..] } else { path }
	return name.split(delimiter).join(' / ')
}

// fetch_mailbox lit l'état des `limit` derniers messages du dossier et de tous
// ceux que `known` contient, puis le contenu des messages encore inconnus.
// `older` demande en plus autant de messages précédant tous ceux-là.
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
			// Les messages plus anciens ont pu être lus ou supprimés ailleurs, et
			// d'autres sont peut-être arrivés entre eux et les derniers.
			oldest := lowest(have.keys())
			if oldest > 0 && oldest < first_uid {
				between := netimap.seq_range(oldest, first_uid - 1)
				flags << read_flags(c.session.uid_fetch(between, '(UID FLAGS)')!)
				first_uid = oldest
			}
			// `flags` couvre tout depuis first_uid : le reste occupe les
			// premières positions du dossier.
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

// lowest renvoie le plus petit UID, ou 0 si la liste est vide.
fn lowest(uids []u32) u32 {
	mut found := u32(0)
	for uid in uids {
		if found == 0 || uid < found {
			found = uid
		}
	}
	return found
}

// batches répartit les messages à lire, les plus récents d'abord. Après une
// longue absence, le surplus est laissé aux réceptions suivantes.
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
	// Les messages de même structure sont demandés ensemble.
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

// mark_read ajoute l'indicateur « lu » aux messages, et ne change rien d'autre.
pub fn (mut c ImapClient) mark_read(marks domain.ReadMarks) ! {
	box := c.session.select_mailbox(marks.folder.remote_path)!
	if box.uid_validity != marks.folder.uid_validity {
		return error('le dossier a changé sur le serveur, actualisez-le')
	}
	if box.read_only {
		return error('le dossier est en lecture seule')
	}
	// Par UID : mark_seen de net.imap désigne les messages par leur position,
	// qui change dès qu'un autre est supprimé.
	c.session.uid_store(netimap.seq_set(marks.uids), '+FLAGS.SILENT', ['\\Seen'])!
}

// move_message déplace un message, ou l'efface définitivement sans `target`.
pub fn (mut c ImapClient) move_message(request domain.MoveRequest) ! {
	box := c.session.select_mailbox(request.folder.remote_path)!
	if box.uid_validity != request.folder.uid_validity {
		return error('le dossier a changé sur le serveur, actualisez-le')
	}
	if box.read_only {
		return error('le dossier est en lecture seule')
	}
	set := netimap.seq_set([request.uid])
	can_move := request.target != none && c.session.supports('MOVE')!
	// EXPUNGE seul effacerait aussi les messages marqués par un autre logiciel :
	// sans UIDPLUS, mieux vaut ne rien changer.
	if !can_move && !c.session.supports('UIDPLUS')! {
		return error('ce serveur ne permet pas de retirer un seul message')
	}
	if target := request.target {
		if request.is_read {
			// La lecture n'a peut-être pas encore été signalée.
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

// save_sent ajoute un message, déjà lu, au dossier des messages envoyés.
pub fn (mut c ImapClient) save_sent(message []u8) ! {
	for folder in c.fetch_folders('')! {
		if folder.folder_type == .sent {
			// Sans date, le serveur retient l'heure du dépôt.
			c.session.append(folder.remote_path, ['\\Seen'], time.Time{}, message)!
			return
		}
	}
	return error('aucun dossier « Envoyés » sur le serveur')
}

// fetch_attachment lit un fichier joint par morceaux, remis décodés à `sink`,
// et renvoie son nom.
pub fn (mut c ImapClient) fetch_attachment(folder domain.Folder, uid u32, attachment domain.Attachment, sink fn ([]u8) !) !string {
	box := c.session.examine_mailbox(folder.remote_path)!
	if box.uid_validity != folder.uid_validity {
		return error('le dossier a changé sur le serveur, actualisez-le')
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
		return error("ce message n'est plus sur le serveur")
	}
	section := if attachment.id == '' { '1' } else { attachment.id }
	mut name := attachment.filename
	if name == part.mime_type() {
		// Le nom n'est parfois donné que par Content-Disposition.
		headers := if attachment.id == '' { 'HEADER' } else { '${section}.MIME' }
		name = mime.filename(c.fetch_section(set, uid, headers, '')!)
		if name == '' {
			name = if part.mime_type() == 'message/rfc822' { 'message.eml' } else { 'piece-jointe' }
		}
	}
	mut decoder := mime.new_stream_decoder(part.encoding)
	mut offset := u64(0)
	for {
		chunk := c.fetch_section(set, uid, section, '<${offset}.${chunk_bytes}>')!
		sink(decoder.write(chunk))!
		offset += u64(chunk.len)
		// La taille annoncée est parfois fausse : seul un morceau vide prouve la fin.
		if chunk.len == 0 || (chunk.len < chunk_bytes && offset >= part.size) {
			break
		}
	}
	if offset == 0 && part.size > 0 {
		return error("le serveur n'a pas envoyé le fichier")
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
	return error("ce message n'est plus sur le serveur")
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
	// Une date illisible laisse place à celle de réception.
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

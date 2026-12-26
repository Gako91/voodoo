module domain

import time

pub enum EmailPriority {
	low
	normal
	high
}

pub enum FolderType {
	inbox
	sent
	drafts
	trash
	spam
	archive
	custom
}

pub struct EmailAddress {
pub mut:
	name    string
	address string
}

pub struct Attachment {
pub mut:
	id           string
	filename     string
	content_type string
	size_bytes   i64
	local_path   string
	from_email   string // message transféré qui contient ce fichier
	content_id   string
	is_inline    bool
}

// is_remote : le fichier d'un message transféré n'est lu qu'à l'envoi.
pub fn (a Attachment) is_remote() bool {
	return a.local_path == '' && a.from_email != ''
}

pub struct Folder {
pub mut:
	id          string
	account_id  string
	name        string
	folder_type FolderType
	parent_id   string
	unread_cnt  int
	total_cnt   int
	remote_path string
	// uid_validity change quand le serveur renumérote le dossier.
	uid_validity u32
	is_synced    bool
	// has_older : le serveur garde des messages plus anciens que la copie locale.
	has_older bool
	// Dossiers virtuels, comme ceux de Gmail : l'un contient aussi les messages de
	// tous les autres, les autres n'en montrent qu'un choix.
	holds_all bool
	is_view   bool
}

pub struct Email {
pub mut:
	id          string
	uid         u32
	account_id  string
	folder_id   string
	message_id  string
	subject     string
	from        EmailAddress
	to          []EmailAddress
	cc          []EmailAddress
	bcc         []EmailAddress
	reply_to    []EmailAddress
	body_text   string
	body_html   string
	has_html    bool // une mise en page est dans la base, lue à part
	html_known  bool // le serveur a déjà été interrogé à ce sujet
	attachments []Attachment
	date        time.Time
	is_read     bool
	is_flagged  bool
	is_draft    bool
	priority    EmailPriority
	in_reply_to string
	references  []string
	created_at  time.Time
	// is_apart : lu par une recherche, hors de la suite continue des messages reçus.
	is_apart bool
}

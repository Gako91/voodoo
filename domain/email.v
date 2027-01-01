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
	from_email   string // forwarded message that contains this file
	content_id   string
	is_inline    bool
}

// is_remote: a forwarded message's file is only read on sending.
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
	// uid_validity changes when the server renumbers the folder.
	uid_validity u32
	is_synced    bool
	// has_older: the server holds messages older than the local copy.
	has_older bool
	// Virtual folders, like Gmail's: one also contains the messages of all the
	// others, the others only show a selection of them.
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
	has_html    bool // the database has a formatted version, read separately
	html_known  bool // the server has already been asked about it
	attachments []Attachment
	date        time.Time
	is_read     bool
	is_flagged  bool
	is_draft    bool
	priority    EmailPriority
	in_reply_to string
	references  []string
	created_at  time.Time
	// is_apart: read by a search, outside the unbroken run of received messages.
	is_apart bool
}

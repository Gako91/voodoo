module domain

// AttachmentRequest identifies an attachment to download.
pub struct AttachmentRequest {
pub:
	account    Account
	folder     Folder
	email_id   string
	uid        u32
	attachment Attachment
}

// HtmlRequest identifies a message whose formatted version is still to be read.
pub struct HtmlRequest {
pub:
	account  Account
	folder   Folder
	email_id string
	uid      u32
}

// ReadMarks identifies messages of a folder read in Voodoo that the server still
// believes unread.
pub struct ReadMarks {
pub:
	folder Folder
	uids   []u32
}

// MarkRequest gathers the reads to report to an account's server.
pub struct MarkRequest {
pub:
	account Account
	marks   []ReadMarks
}

// MessageFlags is the state of a message on the server.
pub struct MessageFlags {
pub:
	uid        u32
	is_read    bool
	is_flagged bool
}

// KnownMailbox describes what the database already holds of a folder.
pub struct KnownMailbox {
pub:
	uid_validity u32
	uids         []u32
	apart        []u32 // read by a search, older than the others
}

// MailboxUpdate is what reading the server tells about a folder.
pub struct MailboxUpdate {
pub:
	folder_id    string
	uid_validity u32
	// All UIDs from first_uid on were checked: a local message in that range that
	// is missing from `flags` was deleted from the server.
	first_uid u32
	has_older bool // there are more messages before first_uid
	flags     []MessageFlags
	emails    []Email
}

// AccountSnapshot gathers an account's folders and those that were read.
pub struct AccountSnapshot {
pub:
	account_id string
	source     ServerConfig // server actually read
	folders    []Folder
	updates    []MailboxUpdate
}

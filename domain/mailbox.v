module domain

// AttachmentRequest désigne un fichier joint à télécharger.
pub struct AttachmentRequest {
pub:
	account    Account
	folder     Folder
	email_id   string
	uid        u32
	attachment Attachment
}

// MessageFlags est l'état d'un message sur le serveur.
pub struct MessageFlags {
pub:
	uid        u32
	is_read    bool
	is_flagged bool
}

// KnownMailbox décrit ce que la base contient déjà d'un dossier.
pub struct KnownMailbox {
pub:
	uid_validity u32
	uids         []u32
}

// MailboxUpdate est ce qu'une lecture du serveur apprend sur un dossier.
pub struct MailboxUpdate {
pub:
	folder_id    string
	uid_validity u32
	// Les UID à partir de first_uid ont tous été vérifiés : un message local
	// absent de `flags` au-delà a été supprimé du serveur.
	first_uid u32
	flags     []MessageFlags
	emails    []Email
}

// AccountSnapshot réunit les dossiers d'un compte et ceux qui ont été lus.
pub struct AccountSnapshot {
pub:
	account_id string
	folders    []Folder
	updates    []MailboxUpdate
}

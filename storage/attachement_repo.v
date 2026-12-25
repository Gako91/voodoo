module storage

import domain

pub struct AttachmentRepository {
pub mut:
	db &Database
}

pub fn new_attachment_repository(db &Database) AttachmentRepository {
	return AttachmentRepository{
		db: db
	}
}

pub fn (r AttachmentRepository) save_attachment(att domain.Attachment) ! {
	// Persistance de la pièce jointe
}

pub fn (r AttachmentRepository) get_attachment(id string) !domain.Attachment {
	return domain.Attachment{
		id: id
	}
}

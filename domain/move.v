module domain

// MoveRequest asks to move a message on the server, or to delete it there for
// good if `target` is missing.
pub struct MoveRequest {
pub:
	account  Account
	folder   Folder
	email_id string
	uid      u32
	is_read  bool
	target   ?Folder
}

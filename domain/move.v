module domain

// MoveRequest demande de déplacer un message sur le serveur, ou de l'y effacer
// définitivement si `target` est absent.
pub struct MoveRequest {
pub:
	account  Account
	folder   Folder
	email_id string
	uid      u32
	is_read  bool
	target   ?Folder
}

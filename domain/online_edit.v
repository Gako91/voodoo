module domain

pub enum OnlineAction {
	save_event
	delete_event
	save_contact
	delete_contact
}

// OnlineEdit is a change to make on the account's server. Only what differs
// between `event` and `event_before` (or the contacts) is sent.
pub struct OnlineEdit {
pub:
	account        Account
	action         OnlineAction
	event_before   Event // without an id: creation
	event          Event
	contact_before Contact
	contact        Contact
}

// OnlineResult is the item as the server saved it.
pub struct OnlineResult {
pub:
	event   Event
	contact Contact
}

// remote_id removes the account's part from a local identifier (`account|id`).
pub fn remote_id(id string) string {
	return id.all_after_first('|')
}

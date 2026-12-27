module domain

pub enum OnlineAction {
	save_event
	delete_event
	save_contact
	delete_contact
}

// OnlineEdit est une modification à faire sur le serveur du compte. Seul ce qui diffère
// entre `event` et `event_before` (ou les contacts) est envoyé.
pub struct OnlineEdit {
pub:
	account        Account
	action         OnlineAction
	event_before   Event // sans identifiant : création
	event          Event
	contact_before Contact
	contact        Contact
}

// OnlineResult est l'élément tel que le serveur l'a enregistré.
pub struct OnlineResult {
pub:
	event   Event
	contact Contact
}

// remote_id retire d'un identifiant local (`compte|identifiant`) celui du compte.
pub fn remote_id(id string) string {
	return id.all_after_first('|')
}

module domain

// Au-delà, l'en-tête dépasserait la longueur de ligne permise.
const max_message_id = 900

// is_message_id reconnaît un identifiant « <…@…> ». Il vient d'un message reçu :
// recopié dans un en-tête, il ne doit pas pouvoir en ajouter un autre.
pub fn is_message_id(text string) bool {
	return text.len > 2 && text.len <= max_message_id && text.starts_with('<')
		&& text.ends_with('>') && !text[1..text.len - 1].contains_any('<>')
		&& text.bytes().all(it > 32 && it < 127)
}

// message_ids extrait les identifiants d'un en-tête, parfois accompagnés de texte.
fn message_ids(header string) []string {
	return header.replace_each(['<', ' <', '>', '> ']).fields().filter(is_message_id(it))
}

// thread renvoie le message auquel répondre et la conversation qui y mène.
pub fn (e Email) thread() (string, []string) {
	ids := message_ids(e.message_id)
	if ids.len == 0 {
		return '', []string{}
	}
	mut references := e.references.filter(is_message_id(it))
	if references.len == 0 {
		// Les en-têtes reçus ne donnent que le message précédent (RFC 5322, 3.6.4).
		previous := message_ids(e.in_reply_to)
		if previous.len == 1 {
			references << previous
		}
	}
	references = references.filter(it != ids[0])
	references << ids[0]
	return ids[0], references
}

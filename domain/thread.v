module domain

// Beyond this, the header would exceed the allowed line length.
const max_message_id = 900

// is_message_id recognizes a "<…@…>" identifier. It comes from a received message:
// copied into a header, it must not be able to add another one.
pub fn is_message_id(text string) bool {
	return text.len > 2 && text.len <= max_message_id && text.starts_with('<')
		&& text.ends_with('>') && !text[1..text.len - 1].contains_any('<>')
		&& text.bytes().all(it > 32 && it < 127)
}

// message_ids extracts the identifiers from a header, which may also contain text.
fn message_ids(header string) []string {
	return header.replace_each(['<', ' <', '>', '> ']).fields().filter(is_message_id(it))
}

// thread returns the message to reply to and the conversation that leads to it.
pub fn (e Email) thread() (string, []string) {
	ids := message_ids(e.message_id)
	if ids.len == 0 {
		return '', []string{}
	}
	mut references := e.references.filter(is_message_id(it))
	if references.len == 0 {
		// The received headers only give the previous message (RFC 5322, 3.6.4).
		previous := message_ids(e.in_reply_to)
		if previous.len == 1 {
			references << previous
		}
	}
	references = references.filter(it != ids[0])
	references << ids[0]
	return ids[0], references
}

module netimap

const people = '(("One" NIL "one" "example.com") ("Two" NIL "two" "example.com") ("Three" NIL "three" "example.com"))'
const envelope = '("Sat, 26 Dec 2026 08:00:00 +0000" "Subject" ${people} NIL NIL ${people} NIL NIL NIL "<a@b>")'

fn test_exchange_separates_addresses_with_spaces() {
	mut d := decoder_over('(UID 7 ENVELOPE ${envelope} BODYSTRUCTURE (("text" "plain" ("charset" NIL) NIL NIL NIL 12 1)("message" "rfc822" NIL NIL NIL "7bit" 900 ${envelope} ("text" "plain" NIL NIL NIL "7bit" 5 1) 20) "mixed"))')
	message := read_msg_att(mut d, 1)!
	assert message.uid == 7
	received := message.envelope or { panic('envelope expected') }
	assert received.to.map(it.addr()) == ['one@example.com', 'two@example.com', 'three@example.com']
	assert received.message_id == '<a@b>'
	structure := message.structure or { panic('structure expected') }
	assert structure.parts.len == 2
	joined := structure.parts[1].message_envelope or { panic('attached message expected') }
	assert joined.to.len == 3
}

fn test_standard_addresses_are_still_read() {
	mut d := decoder_over(people.replace(') (', ')('))
	addresses := read_address_list(mut d)!
	assert addresses.len == 3
}

// decoder_over builds a decoder that reads a fixed buffer, which is how the
// grammar is tested without a server.
fn decoder_over(s string) &Decoder {
	bytes := s.bytes()
	return &Decoder{
		buf:    bytes
		filled: bytes.len
	}
}

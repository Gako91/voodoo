module domain

// tidy_signature keeps leading spaces on a line, but not the blank lines around.
fn tidy_signature(raw string) string {
	return raw.replace('\r\n', '\n').trim_right(' \t\n').trim_left('\n')
}

// sign writes the signature in the message, before the quote if there is one, or
// replaces the previous account's. A signature that the user edited or removed is
// no longer recognized: the text is then left as is.
pub fn (mut d Draft) sign(text string) {
	// In a reply, "-- " would make the quote look like the signature.
	block := if text == '' || d.quote_start != '' { text } else { '-- \n${text}' }
	quote := d.quote_index()
	if d.signature != '' {
		at := line_index(d.body[..quote], d.signature) or { return }
		mut rest := d.body[at + d.signature.len..]
		if block == '' {
			rest = rest.trim_left('\n')
		}
		d.body = d.body[..at] + block + rest
	} else if block != '' {
		before := d.body[..quote].trim_right('\n')
		after := d.body[quote..]
		d.body = before + '\n\n' + block + if after == '' { '' } else { '\n\n' + after }
	}
	d.signature = block
}

// quote_index is the end of the user's text: the start of the quote, or the end
// of the message.
fn (d Draft) quote_index() int {
	if d.quote_start == '' {
		return d.body.len
	}
	return d.body.index(d.quote_start) or { d.body.len }
}

// line_index finds the last occurrence of `text` made of whole lines: a short
// signature may also appear within a sentence.
fn line_index(body string, text string) ?int {
	mut end := body.len
	for {
		at := body[..end].last_index(text) or { return none }
		after := at + text.len
		if (at == 0 || body[at - 1] == `\n`) && (after == body.len || body[after] == `\n`) {
			return at
		}
		end = after - 1
	}
	return none
}

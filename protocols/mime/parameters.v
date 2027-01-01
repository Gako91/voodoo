module mime

import encoding.base64

// encode_header encodes a non-ASCII text as RFC 2047 words of at most 75
// characters, without splitting a character.
pub fn encode_header(text string) string {
	if text.is_ascii() {
		return text
	}
	mut words := []string{}
	mut current := ''
	for r in text.runes() {
		if current.len + r.str().len > 45 {
			words << '=?UTF-8?B?${base64.encode_str(current)}?='
			current = ''
		}
		current += r.str()
	}
	words << '=?UTF-8?B?${base64.encode_str(current)}?='
	return words.join(' ')
}

// parameter reads a MIME parameter, including a split or encoded one (RFC 2231).
pub fn parameter(params map[string]string, name string) string {
	mut lower := map[string]string{}
	for key, value in params {
		lower[key.to_lower()] = value
	}
	if value := lower['${name}*'] {
		charset, text := split_charset(value)
		return decode_charset(decode_percent(text), charset)
	}
	mut bytes := []u8{}
	mut charset := ''
	for i := 0; true; i++ {
		if value := lower['${name}*${i}*'] {
			mut text := value
			if i == 0 {
				charset, text = split_charset(value)
			}
			bytes << decode_percent(text)
		} else if plain := lower['${name}*${i}'] {
			bytes << plain.bytes()
		} else {
			break
		}
	}
	if bytes.len > 0 {
		return decode_charset(bytes, charset)
	}
	return decode_header(lower[name])
}

// split_charset splits `charset'language'text`.
fn split_charset(value string) (string, string) {
	parts := value.split_nth("'", 3)
	return if parts.len == 3 { parts[0], parts[2] } else { '', value }
}

fn decode_percent(text string) []u8 {
	mut out := []u8{cap: text.len}
	for i := 0; i < text.len; i++ {
		if text[i] == `%` && i + 2 < text.len && hex_value(text[i + 1]) >= 0
			&& hex_value(text[i + 2]) >= 0 {
			out << u8(hex_value(text[i + 1]) * 16 + hex_value(text[i + 2]))
			i += 2
		} else {
			out << text[i]
		}
	}
	return out
}

// filename looks for the file name in the headers of a part.
pub fn filename(headers string) string {
	unfolded := headers.replace('\r\n', '\n').replace('\n ', ' ').replace('\n\t', ' ')
	mut found := ''
	for line in unfolded.split('\n') {
		name := line.all_before(':').trim_space().to_lower()
		if name == 'content-disposition' {
			value := parameter(read_parameters(line.all_after(':')), 'filename')
			if value != '' {
				return value
			}
		} else if name == 'content-type' {
			found = parameter(read_parameters(line.all_after(':')), 'name')
		}
	}
	return found
}

// read_parameters reads `value; key=text; key="quoted; text"`.
fn read_parameters(value string) map[string]string {
	mut params := map[string]string{}
	mut fields := []string{}
	mut current := []u8{}
	mut quoted := false
	for i := 0; i < value.len; i++ {
		c := value[i]
		if quoted && c == `\\` && i + 1 < value.len {
			i++
			current << value[i]
		} else if c == `"` {
			quoted = !quoted
		} else if c == `;` && !quoted {
			fields << current.bytestr()
			current.clear()
		} else {
			current << c
		}
	}
	fields << current.bytestr()
	for field in fields#[1..] {
		params[field.all_before('=').trim_space().to_lower()] = field.all_after('=').trim_space()
	}
	return params
}

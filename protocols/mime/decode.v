module mime

import encoding.base64
import encoding.iconv
import encoding.utf8

// decode_text decodes the content of a text part. It never returns an error: a
// damaged message must stay as readable as possible.
pub fn decode_text(raw string, encoding string, charset string) string {
	bytes := match encoding.trim_space().to_lower() {
		'base64' { decode_base64(raw) }
		'quoted-printable' { decode_quoted_printable(raw) }
		else { raw.bytes() }
	}
	return decode_charset(bytes, charset).replace('\r\n', '\n').replace('\r', '\n')
}

// decode_base64 tolerates stray characters and a truncated end.
fn decode_base64(raw string) []u8 {
	mut clean := []u8{cap: raw.len}
	for c in raw {
		if c.is_alnum() || c == `+` || c == `/` {
			clean << c
		}
	}
	if clean.len % 4 == 1 {
		clean.delete_last()
	}
	for clean.len % 4 != 0 {
		clean << `=`
	}
	return base64.decode(clean.bytestr())
}

fn hex_value(c u8) int {
	return match c {
		`0`...`9` { int(c - `0`) }
		`a`...`f` { int(c - `a`) + 10 }
		`A`...`F` { int(c - `A`) + 10 }
		else { -1 }
	}
}

fn decode_quoted_printable(raw string) []u8 {
	mut out := []u8{cap: raw.len}
	mut i := 0
	for i < raw.len {
		if raw[i] != `=` {
			out << raw[i]
			i++
			continue
		}
		// `=` at the end of a line: the line continues.
		mut end := i + 1
		for end < raw.len && raw[end] in [` `, `\t`, `\r`] {
			end++
		}
		if end >= raw.len || raw[end] == `\n` {
			i = end + 1
			continue
		}
		if i + 2 < raw.len && hex_value(raw[i + 1]) >= 0 && hex_value(raw[i + 2]) >= 0 {
			out << u8(hex_value(raw[i + 1]) * 16 + hex_value(raw[i + 2]))
			i += 3
			continue
		}
		out << raw[i]
		i++
	}
	return out
}

// decode_charset converts to UTF-8. A missing, unknown or false charset is
// treated as UTF-8 if valid, otherwise as Windows-1252.
fn decode_charset(bytes []u8, charset string) string {
	name := charset.all_before('*').trim_space().to_lower()
	text := bytes.bytestr()
	if name !in ['', 'utf-8', 'utf8', 'us-ascii', 'ascii', 'iso-8859-1', 'latin1'] {
		if converted := iconv.encoding_to_vstring(bytes, name) {
			return converted.replace('\0', '')
		}
	}
	if utf8.validate_str(text) {
		return text.replace('\0', '')
	}
	// Windows-1252 leaves five bytes undefined, hence a last fallback.
	mut runes := []rune{cap: bytes.len}
	if converted := iconv.encoding_to_vstring(bytes, 'windows-1252') {
		return converted.replace('\0', '')
	}
	for b in bytes {
		if b != 0 {
			runes << rune(b)
		}
	}
	return runes.string()
}

// decode_header decodes the encoded words (RFC 2047) of a subject or a name.
pub fn decode_header(value string) string {
	mut out := ''
	// A character may be split between two adjacent words: their bytes are joined
	// before conversion.
	mut pending := []u8{}
	mut charset := ''
	mut rest := value
	for rest != '' {
		start := rest.index('=?') or { break }
		word := parse_encoded_word(rest[start..]) or {
			out += decode_charset(pending, charset) + decode_charset(rest[..start + 2].bytes(), '')
			pending.clear()
			rest = rest[start + 2..]
			continue
		}
		gap := rest[..start]
		if pending.len == 0 || gap.trim_space() != '' || word.charset != charset {
			out += decode_charset(pending, charset)
			// The space between two encoded words does not count.
			if pending.len == 0 || gap.trim_space() != '' {
				out += decode_charset(gap.bytes(), '')
			}
			pending.clear()
		}
		charset = word.charset
		pending << word.bytes
		rest = rest[start + word.length..]
	}
	out += decode_charset(pending, charset) + decode_charset(rest.bytes(), '')
	return out.replace('\r', '').replace('\n', ' ').trim_space()
}

struct EncodedWord {
	charset string
	bytes   []u8
	length  int
}

// parse_encoded_word reads `=?charset?B?text?=` at the start of `s`.
fn parse_encoded_word(s string) ?EncodedWord {
	first := s.index_after('?', 2)?
	second := s.index_after('?', first + 1)?
	end := s.index_after('?=', second + 1)?
	charset := s[2..first]
	text := s[second + 1..end]
	if charset == '' || charset.contains_any(' \t') || text.contains_any(' \t') {
		return none
	}
	bytes := match s[first + 1..second].to_lower() {
		'b' { decode_base64(text) }
		'q' { decode_quoted_printable(text.replace('_', ' ')) }
		else { return none }
	}
	return EncodedWord{
		charset: charset.to_lower()
		bytes:   bytes
		length:  end + 2
	}
}

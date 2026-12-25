module mime

// StreamDecoder décode un fichier joint reçu par morceaux.
pub struct StreamDecoder {
	encoding string
mut:
	rest []u8 // octets reçus mais pas encore décodables
}

pub fn new_stream_decoder(encoding string) StreamDecoder {
	return StreamDecoder{
		encoding: encoding.trim_space().to_lower()
	}
}

pub fn (mut d StreamDecoder) write(chunk string) []u8 {
	match d.encoding {
		'base64' {
			for c in chunk {
				if c.is_alnum() || c == `+` || c == `/` {
					d.rest << c
				}
			}
			return d.take(d.rest.len - d.rest.len % 4)
		}
		'quoted-printable' {
			// Une séquence `=XX` ne traverse jamais une fin de ligne.
			d.rest << chunk.bytes()
			return d.take(d.rest.last_index(`\n`) + 1)
		}
		else {
			return chunk.bytes()
		}
	}
}

pub fn (mut d StreamDecoder) finish() []u8 {
	return d.take(d.rest.len)
}

fn (mut d StreamDecoder) take(count int) []u8 {
	if count == 0 {
		return []
	}
	ready := d.rest[..count].bytestr()
	d.rest = d.rest[count..].clone()
	return if d.encoding == 'base64' {
		decode_base64(ready)
	} else {
		decode_quoted_printable(ready)
	}
}

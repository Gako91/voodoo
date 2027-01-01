module imap

import i18n
import protocols.netimap
import protocols.mime
import domain

// TextPart identifies the part of the message that carries the text to read.
struct TextPart {
	section  string
	encoding string
	charset  string
	is_html  bool
	size     u32
}

struct Content {
mut:
	plain       ?TextPart
	html        ?TextPart
	text        ?TextPart
	attachments []domain.Attachment
}

fn (p TextPart) decode(raw string) string {
	decoded := mime.decode_text(raw, p.encoding, p.charset)
	text := if p.is_html { mime.html_to_text(decoded) } else { decoded.trim_space() }
	return if p.size > max_text_bytes {
		'${text}\n\n${i18n.tr('[Message truncated]')}'
	} else {
		text
	}
}

// inspect picks the text to read and lists the attachments, from the message's
// structure alone: nothing else is downloaded.
fn inspect(structure netimap.BodyStructure) Content {
	mut content := Content{}
	walk(structure, '', mut content)
	content.text = content.plain
	if content.text == none {
		content.text = content.html
	}
	return content
}

fn walk(part netimap.BodyStructure, section string, mut content Content) {
	if part.parts.len > 0 {
		for i, child in part.parts {
			walk(child, if section == '' { '${i + 1}' } else { '${section}.${i + 1}' }, mut content)
		}
		return
	}
	kind := part.mime_type()
	filename := mime.parameter(part.params, 'name')
	if filename == '' && kind in ['text/plain', 'text/html'] {
		text := TextPart{
			section:  if section == '' { '1' } else { section }
			encoding: part.encoding
			charset:  mime.parameter(part.params, 'charset')
			is_html:  kind == 'text/html'
			size:     part.size
		}
		// An empty plain text sometimes comes with the real HTML content.
		if text.is_html && content.html == none {
			content.html = text
		} else if !text.is_html && content.plain == none && part.size > 2 {
			content.plain = text
		}
		return
	}
	// An unnamed image is part of the layout.
	if filename == '' && kind.starts_with('image/') {
		return
	}
	content.attachments << domain.Attachment{
		id:           section
		filename:     if filename == '' { kind } else { filename }
		content_type: kind
		size_bytes:   if part.encoding.to_lower() == 'base64' {
			i64(part.size) * 3 / 4
		} else {
			i64(part.size)
		}
	}
}

// find_part finds the part that `section` refers to, for example "2.1".
fn find_part(structure netimap.BodyStructure, section string) ?netimap.BodyStructure {
	if section == '' {
		return if structure.parts.len == 0 { structure } else { none }
	}
	mut part := structure
	for step in section.split('.') {
		index := step.int() - 1
		if index < 0 || index >= part.parts.len {
			return none
		}
		part = part.parts[index]
	}
	return part
}

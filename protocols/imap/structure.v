module imap

import net.imap as netimap
import protocols.mime
import domain

// TextPart désigne la partie du message qui porte le texte à lire.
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
	return if p.size > max_text_bytes { '${text}\n\n[Message tronqué]' } else { text }
}

// inspect choisit le texte à lire et liste les pièces jointes, d'après la
// seule structure du message : rien d'autre n'est téléchargé.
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
		// Un texte brut vide accompagne parfois le vrai contenu HTML.
		if text.is_html && content.html == none {
			content.html = text
		} else if !text.is_html && content.plain == none && part.size > 2 {
			content.plain = text
		}
		return
	}
	// Une image sans nom fait partie de la mise en page.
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

// find_part retrouve la partie désignée par `section`, par exemple « 2.1 ».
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

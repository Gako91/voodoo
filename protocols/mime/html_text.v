module mime

import encoding.html
import strings

const hidden_tags = ['script', 'style', 'head', 'title', 'template', 'svg']
const line_tags = ['div', 'tr', 'table', 'section', 'article', 'header', 'footer', 'ul', 'ol',
	'hr', 'center']
const paragraph_tags = ['p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'pre']

// html_to_text extrait le texte lisible d'un e-mail HTML. Rien n'est exécuté
// ni téléchargé ; les liens sont numérotés et rappelés à la fin.
pub fn html_to_text(source string) string {
	mut out := strings.new_builder(source.len / 2)
	mut links := []string{}
	mut href := ''
	mut i := 0
	for i < source.len {
		if source[i] != `<` {
			end := source.index_after('<', i) or { source.len }
			out.write_string(clean_text(source[i..end]))
			i = end
			continue
		}
		// Sans découper `source` : une copie par balise rendrait la durée quadratique.
		if i + 3 < source.len && source[i + 1] == `!` && source[i + 2] == `-`
			&& source[i + 3] == `-` {
			end := source.index_after('-->', i + 4) or { break }
			i = end + 3
			continue
		}
		// `a < b` n'est pas une balise.
		if i + 1 >= source.len || !(source[i + 1].is_letter() || source[i + 1] in [
			`/`,
			`!`,
			`?`,
		]) {
			out.write_string('<')
			i++
			continue
		}
		end := tag_end(source, i)
		tag := source[i + 1..end]
		closing := tag.starts_with('/')
		name := tag_name(tag)
		i = if end < source.len { end + 1 } else { end }
		if !closing && name in hidden_tags {
			i = skip_element(source, i, name)
			continue
		}
		match true {
			name == 'br' {
				out.write_string('\n')
			}
			name == 'li' {
				out.write_string(if closing { '\n' } else { '\n- ' })
			}
			name in paragraph_tags {
				out.write_string('\n\n')
			}
			name in line_tags {
				out.write_string('\n')
			}
			name == 'td' || name == 'th' {
				out.write_string(' ')
			}
			name == 'a' && !closing {
				href = html.unescape(attribute(tag, 'href'), all: true).trim_space()
			}
			name == 'a' {
				lower := href.to_lower()
				if lower.starts_with('http://') || lower.starts_with('https://') {
					if href !in links {
						links << href
					}
					out.write_string(' [${links.index(href) + 1}]')
				}
				href = ''
			}
			else {}
		}
	}
	mut text := tidy(out.str())
	if links.len > 0 {
		text += '\n\nLiens :'
		for n, link in links {
			text += '\n[${n + 1}] ${link}'
		}
	}
	return text.trim_space()
}

fn clean_text(raw string) string {
	flat := raw.replace_each(['\r', ' ', '\n', ' ', '\t', ' '])
	text := if flat.contains('&') { html.unescape(flat, all: true) } else { flat }
	// Espaces insécables et caractères invisibles de remplissage.
	return text.replace_each(['\u00a0', ' ', '\u200b', '', '\u200c', '', '\u034f', '', '\u00ad',
		'', '\ufeff', ''])
}

// tag_end trouve le `>` final, en ignorant ceux des attributs entre guillemets.
fn tag_end(source string, start int) int {
	mut quote := u8(0)
	for i in start + 1 .. source.len {
		c := source[i]
		if quote != 0 {
			if c == quote {
				quote = 0
			}
		} else if (c == `"` || c == `'`) && source[i - 1] in [`=`, ` `] {
			quote = c
		} else if c == `>` {
			return i
		}
	}
	return source.len
}

fn tag_name(tag string) string {
	mut end := if tag.starts_with('/') { 1 } else { 0 }
	start := end
	for end < tag.len && tag[end].is_alnum() {
		end++
	}
	return tag[start..end].to_lower()
}

// skip_element renvoie la position qui suit `</name>`.
fn skip_element(source string, start int, name string) int {
	_, after := find_close(source, start, name) or { return source.len }
	return after
}

// find_close renvoie le début de `</name>` et la position qui le suit.
fn find_close(source string, start int, name string) ?(int, int) {
	mut i := start
	for {
		i = source.index_after('</', i)?
		end := source.index_after('>', i)?
		if tag_name(source[i + 1..end]) == name {
			return i, end + 1
		}
		i += 2
	}
	return none
}

fn attribute(tag string, name string) string {
	lower := tag.to_lower_ascii()
	mut at := 0
	for {
		at = lower.index_after(name, at) or { return '' }
		before := if at > 0 { tag[at - 1] } else { ` ` }
		mut i := at + name.len
		at = i
		for i < tag.len && tag[i].is_space() {
			i++
		}
		if !before.is_space() || i >= tag.len || tag[i] != `=` {
			continue
		}
		i++
		for i < tag.len && tag[i].is_space() {
			i++
		}
		if i >= tag.len {
			return ''
		}
		if tag[i] in [`"`, `'`] {
			end := tag.index_after(tag[i].ascii_str(), i + 1) or { tag.len }
			return tag[i + 1..end]
		}
		return tag[i..].fields()[0] or { '' }
	}
	return ''
}

// tidy réduit les espaces et garde au plus une ligne vide.
fn tidy(text string) string {
	mut lines := []string{}
	for raw in text.split('\n') {
		line := raw.fields().join(' ')
		if line == '' && (lines.len == 0 || lines.last() == '') {
			continue
		}
		lines << line
	}
	return lines.join('\n').trim_space()
}

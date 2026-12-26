module mime

import encoding.html
import strings

// Tout ce qui n'est pas dans ces listes est retiré : un nouvel élément HTML est
// donc refusé tant qu'il n'a pas été examiné.
const safe_tags = ['a', 'abbr', 'address', 'article', 'aside', 'b', 'bdi', 'bdo', 'big', 'blockquote',
	'body', 'br', 'caption', 'center', 'cite', 'code', 'col', 'colgroup', 'dd', 'del', 'dfn', 'div',
	'dl', 'dt', 'em', 'figcaption', 'figure', 'font', 'footer', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
	'header', 'hr', 'i', 'img', 'ins', 'kbd', 'li', 'main', 'mark', 'ol', 'p', 'pre', 'q', 's',
	'samp', 'section', 'small', 'span', 'strike', 'strong', 'sub', 'sup', 'table', 'tbody', 'td',
	'tfoot', 'th', 'thead', 'time', 'tr', 'tt', 'u', 'ul', 'var', 'wbr']
const safe_attributes = ['abbr', 'align', 'alt', 'bgcolor', 'border', 'cellpadding', 'cellspacing',
	'class', 'color', 'cols', 'colspan', 'dir', 'face', 'height', 'id', 'lang', 'noshade', 'nowrap',
	'reversed', 'rowspan', 'size', 'span', 'start', 'style', 'title', 'type', 'valign', 'value',
	'width']
// Leur contenu n'est pas du texte à lire.
const dropped_elements = ['script', 'title', 'template', 'svg', 'math', 'iframe', 'object', 'audio',
	'video', 'select', 'textarea', 'noembed', 'noframes', 'xmp']
const inline_images = ['data:image/png;base64,', 'data:image/jpeg;base64,', 'data:image/jpg;base64,',
	'data:image/gif;base64,', 'data:image/webp;base64,', 'data:image/bmp;base64,']

// SafeHtml est un message réécrit sans rien d'actif.
pub struct SafeHtml {
pub:
	html    string
	blocked int // images distantes retirées
}

struct Attribute {
	name  string
	value string
}

// sanitize_html réécrit un message en ne gardant que sa mise en page. Les images
// distantes, qui signalent la lecture à l'expéditeur, exigent `remote_images` ;
// celles d'un pixel ne servent qu'à cela et sont toujours retirées.
pub fn sanitize_html(source string, remote_images bool) SafeHtml {
	mut out := strings.new_builder(source.len + 1024)
	mut blocked := 0
	mut unclosed := map[string]bool{}
	mut i := 0
	for i < source.len {
		if source[i] != `<` {
			end := source.index_after('<', i) or { source.len }
			out.write_string(source[i..end].replace('>', '&gt;'))
			i = end
			continue
		}
		if i + 3 < source.len && source[i + 1] == `!` && source[i + 2] == `-`
			&& source[i + 3] == `-` {
			end := source.index_after('-->', i + 4) or { break }
			i = end + 3
			continue
		}
		if i + 1 >= source.len
			|| !(source[i + 1].is_letter() || source[i + 1] in [`/`, `!`, `?`]) {
			out.write_string('&lt;')
			i++
			continue
		}
		end := tag_end(source, i)
		tag := source[i + 1..end]
		name := tag_name(tag)
		i = if end < source.len { end + 1 } else { end }
		if tag.starts_with('/') {
			if name in safe_tags && name != 'body' {
				out.write_string('</${name}>')
			}
			continue
		}
		if name == 'style' {
			css_end, after := find_close(source, i, name) or { source.len, source.len }
			clean, found := safe_css(source[i..css_end], remote_images)
			blocked += found
			out.write_string('<style>${clean}</style>')
			i = after
			continue
		}
		if name in dropped_elements {
			if name !in unclosed {
				if _, after := find_close(source, i, name) {
					i = after
				} else if name == 'script' {
					break
				} else {
					// Un élément jamais fermé ne doit pas emporter le reste du message,
					// ni être recherché à chaque fois.
					unclosed[name] = true
				}
			}
			continue
		}
		if name in safe_tags {
			blocked += write_tag(mut out, name, parse_attributes(tag[name.len..]), remote_images)
		}
	}
	return SafeHtml{
		html:    out.str()
		blocked: blocked
	}
}

// write_tag écrit une balise permise et renvoie le nombre d'images retirées.
fn write_tag(mut out strings.Builder, name string, attributes []Attribute, remote_images bool) int {
	mut blocked := 0
	is_tracker := name == 'img' && attributes.any(it.name in ['width', 'height']
		&& it.value.trim_space().trim_string_right('px') in ['0', '1'])
	out.write_string('<${name}')
	mut has_title := false
	mut link := ''
	for attribute in attributes {
		mut value := attribute.value
		match true {
			attribute.name == 'href' && name == 'a' {
				link = safe_link(value)
				continue
			}
			(attribute.name == 'src' && name == 'img')
				|| (attribute.name == 'background' && name in ['table', 'td', 'th', 'tr', 'body']) {
				value = image_source(value)
				if value.starts_with('https:') && (is_tracker || !remote_images) {
					if !is_tracker {
						blocked++
					}
					continue
				}
				if value == '' {
					continue
				}
			}
			attribute.name == 'style' {
				clean, found := safe_css(value, remote_images)
				value = clean
				blocked += found
			}
			attribute.name !in safe_attributes {
				continue
			}
			else {}
		}
		has_title = has_title || attribute.name == 'title'
		out.write_string(' ${attribute.name}="${escape_value(value)}"')
	}
	if link != '' {
		out.write_string(' href="${escape_value(link)}" target="_blank" rel="noreferrer"')
		// L'adresse réelle, que le texte du lien peut cacher.
		if !has_title {
			out.write_string(' title="${escape_value(link)}"')
		}
	}
	out.write_string('>')
	return blocked
}

fn escape_value(value string) string {
	// Une image incluse pèse des Mo : elle n'est recopiée que s'il le faut.
	if !value.contains_any('&"<>') {
		return value
	}
	return value.replace_each(['&', '&amp;', '"', '&quot;', '<', '&lt;', '>', '&gt;'])
}

// parse_attributes lit les attributs d'une balise ; le premier de chaque nom compte.
fn parse_attributes(tag string) []Attribute {
	mut found := []Attribute{}
	mut names := map[string]bool{}
	mut i := 0
	for i < tag.len {
		if tag[i].is_space() || tag[i] in [`/`, `=`] {
			i++
			continue
		}
		mut start := i
		for i < tag.len && !tag[i].is_space() && tag[i] !in [`/`, `=`] {
			i++
		}
		name := tag[start..i].to_lower()
		for i < tag.len && tag[i].is_space() {
			i++
		}
		mut value := ''
		if i < tag.len && tag[i] == `=` {
			i++
			for i < tag.len && tag[i].is_space() {
				i++
			}
			if i < tag.len && tag[i] in [`"`, `'`] {
				start = i + 1
				i = tag.index_after(tag[i].ascii_str(), start) or { tag.len }
				value = tag[start..i]
				i++
			} else {
				start = i
				for i < tag.len && !tag[i].is_space() {
					i++
				}
				value = tag[start..i]
			}
		}
		if name !in names {
			names[name] = true
			text := if value.contains('&') { html.unescape(value, all: true) } else { value }
			found << Attribute{name, text}
		}
	}
	return found
}

// compact_url retire ce que les navigateurs ignorent dans une adresse, et qui
// pourrait cacher « javascript: ».
fn compact_url(value string) string {
	mut clean := true
	for c in value {
		if c <= 32 || c == 127 {
			clean = false
			break
		}
	}
	if clean {
		return value
	}
	mut out := []u8{cap: value.len}
	for c in value {
		if c > 32 && c != 127 {
			out << c
		}
	}
	return out.bytestr()
}

fn safe_link(value string) string {
	url := compact_url(value)
	lower := url.to_lower()
	if lower.starts_with('//') {
		return 'https:${url}'
	}
	return if lower.starts_with('https://') || lower.starts_with('http://')
		|| lower.starts_with('mailto:') {
		url
	} else {
		''
	}
}

// image_source renvoie une image incluse, une adresse toujours chiffrée, ou rien.
fn image_source(value string) string {
	url := compact_url(value)
	lower := url[..int_min(url.len, 40)].to_lower()
	if lower.starts_with('//') {
		return 'https:${url}'
	}
	if lower.starts_with('http://') || lower.starts_with('https://') {
		return 'https://' + url.all_after_first('://')
	}
	return if inline_images.any(lower.starts_with(it)) { url } else { '' }
}

// safe_css compte les images d'une feuille de style. La politique du cadre les
// bloque ; ici, elles ne sont neutralisées que par prudence.
fn safe_css(css string, remote_images bool) (string, int) {
	clean := css.replace_each(['<!--', '', '-->', '', '<', ''])
	if remote_images {
		return clean, 0
	}
	lower := clean.to_lower()
	mut blocked := 0
	mut out := strings.new_builder(clean.len)
	mut from := 0
	for {
		at := lower.index_after('url(', from) or { break }
		end := lower.index_after(')', at) or { lower.len }
		target := lower[at + 4..end].trim(' \t\n"\'')
		if target.starts_with('data:') {
			out.write_string(clean[from..end])
		} else {
			blocked++
			out.write_string(clean[from..at] + 'url(')
		}
		from = end
	}
	out.write_string(clean[from..])
	return out.str(), blocked
}

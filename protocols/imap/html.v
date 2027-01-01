module imap

import domain
import encoding.base64
import i18n
import protocols.netimap
import protocols.mime

// Beyond these, the layout is truncated and the embedded images are left out.
const max_html_bytes = 1024 * 1024
const max_inline_bytes = 8 * 1024 * 1024
const inline_kinds = ['image/png', 'image/jpeg', 'image/jpg', 'image/gif', 'image/webp', 'image/bmp']

// fetch_html reads a message's layout, attached images included, or returns an
// empty text if it has none.
pub fn (mut c ImapClient) fetch_html(folder domain.Folder, uid u32) !string {
	box := c.session.examine_mailbox(folder.remote_path)!
	if box.uid_validity != folder.uid_validity {
		return error(i18n.tr('the folder has changed on the server, refresh it'))
	}
	for m in c.session.uid_fetch(netimap.seq_set([uid]), '(UID BODYSTRUCTURE)')! {
		if m.uid == uid {
			structure := m.structure or { return '' }
			return c.read_html(structure, uid)!
		}
	}
	return error(i18n.tr('this message is no longer on the server'))
}

// read_html reads the HTML part described by `structure`, with the folder open.
fn (mut c ImapClient) read_html(structure netimap.BodyStructure, uid u32) !string {
	part := inspect(structure).html or { return '' }
	set := netimap.seq_set([uid])
	raw := c.fetch_section(set, uid, part.section, '<0.${max_html_bytes}>')!
	source := mime.decode_text(raw, part.encoding, part.charset)
	return c.embed_images(source, structure, uid)!
}

struct InlineImage {
	section string
	part    netimap.BodyStructure
}

// embed_images replaces "cid:" references with the images attached to the message.
fn (mut c ImapClient) embed_images(source string, structure netimap.BodyStructure, uid u32) !string {
	if !source.contains('cid:') {
		return source
	}
	mut images := map[string]InlineImage{}
	collect_images(structure, '', mut images)
	mut references := images.keys().filter(source.contains('cid:${it}'))
	// Longest to shortest: "img1" is also the beginning of "img10".
	references.sort(a.len > b.len)
	mut left := max_inline_bytes
	mut replacements := []string{}
	for reference in references {
		image := images[reference]
		if int(image.part.size) > left {
			continue
		}
		left -= int(image.part.size)
		raw := c.fetch_section(netimap.seq_set([uid]), uid, image.section, '')!
		mut decoder := mime.new_stream_decoder(image.part.encoding)
		mut bytes := decoder.write(raw)
		bytes << decoder.finish()
		replacements << 'cid:${reference}'
		replacements << 'data:${image.part.mime_type()};base64,${base64.encode(bytes)}'
	}
	return if replacements.len == 0 { source } else { source.replace_each(replacements) }
}

fn collect_images(part netimap.BodyStructure, section string, mut images map[string]InlineImage) {
	for i, child in part.parts {
		collect_images(child, if section == '' { '${i + 1}' } else { '${section}.${i + 1}' }, mut images)
	}
	id := part.id.trim('<> ')
	if id != '' && section != '' && part.mime_type() in inline_kinds {
		images[id] = InlineImage{section, part}
		// The address is sometimes URL-encoded.
		images[id.replace('@', '%40')] = InlineImage{section, part}
	}
}

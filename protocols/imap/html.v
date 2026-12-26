module imap

import domain
import encoding.base64
import net.imap as netimap
import protocols.mime

// Au-delà, la mise en page est tronquée, et les images incluses sont omises.
const max_html_bytes = 1024 * 1024
const max_inline_bytes = 8 * 1024 * 1024
const inline_kinds = ['image/png', 'image/jpeg', 'image/jpg', 'image/gif', 'image/webp', 'image/bmp']

// fetch_html lit la mise en page d'un message, images jointes comprises, ou
// renvoie un texte vide s'il n'en a pas.
pub fn (mut c ImapClient) fetch_html(folder domain.Folder, uid u32) !string {
	box := c.session.examine_mailbox(folder.remote_path)!
	if box.uid_validity != folder.uid_validity {
		return error('le dossier a changé sur le serveur, actualisez-le')
	}
	for m in c.session.uid_fetch(netimap.seq_set([uid]), '(UID BODYSTRUCTURE)')! {
		if m.uid == uid {
			structure := m.structure or { return '' }
			return c.read_html(structure, uid)!
		}
	}
	return error("ce message n'est plus sur le serveur")
}

// read_html lit la partie HTML décrite par `structure`, le dossier étant ouvert.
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

// embed_images remplace les renvois « cid: » par les images jointes au message.
fn (mut c ImapClient) embed_images(source string, structure netimap.BodyStructure, uid u32) !string {
	if !source.contains('cid:') {
		return source
	}
	mut images := map[string]InlineImage{}
	collect_images(structure, '', mut images)
	mut references := images.keys().filter(source.contains('cid:${it}'))
	// Du plus long au plus court : « img1 » est aussi le début de « img10 ».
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
		// L'adresse est parfois encodée comme une URL.
		images[id.replace('@', '%40')] = InlineImage{section, part}
	}
}

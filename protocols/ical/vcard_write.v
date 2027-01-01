module ical

import domain
import i18n
import time

// Detail is an email address or a number, with its label.
struct Detail {
	label string
	value string
}

// Words of the standard for the known labels.
const label_types = {
	'mobile': 'CELL'
	'work':   'WORK'
	'home':   'HOME'
	'fax':    'FAX'
	'other':  'OTHER'
}

// new_card describes a contact in a new card.
pub fn new_card(contact domain.Contact) string {
	mut lines := ['VERSION:3.0', 'PRODID:-//Voodoo//Voodoo//EN', 'UID:${escape(contact.vcard_uid)}',
		'N:;;;;', 'FN:']
	patch_card(mut lines, domain.Contact{}, contact)
	lines.prepend('BEGIN:VCARD')
	lines << 'END:VCARD'
	return File{lines}.text()
}

// edit_card applies to the card what differs between `before` and `contact`. The
// rest, photo included, is returned as is; without a difference, everything is.
pub fn edit_card(source string, before domain.Contact, contact domain.Contact) !string {
	mut file := open_file(source)
	mut first, mut last := -1, -1
	for i, line in file.lines {
		kind, value := boundary(line)
		if value != 'VCARD' {
			continue
		}
		if kind == 'BEGIN' && first < 0 {
			first = i
		} else if kind == 'END' && first >= 0 {
			last = i
			break
		}
	}
	if last < 0 {
		return error(i18n.tr('the contact on the server is unreadable'))
	}
	mut lines := file.lines[first + 1..last].clone()
	if value_of(lines, 'VERSION') == '2.1' {
		return error(i18n.tr('this contact is in a format too old to be edited'))
	}
	patch_card(mut lines, before, contact)
	if lines == file.lines[first + 1..last] {
		return source
	}
	now := time.utc()
	set_line(mut lines, 'REV', 'REV:${now.custom_format('YYYYMMDD')}T${now.custom_format('HHmmss')}Z')
	mut out := file.lines[..first + 1].clone()
	out << lines
	out << file.lines[last..]
	return File{out}.text()
}

fn patch_card(mut lines []string, before domain.Contact, contact domain.Contact) {
	if contact.first_name != before.first_name || contact.last_name != before.last_name {
		set_line(mut lines, 'N', fields_line('N', value_of(lines, 'N'), 5, [
			contact.last_name,
			contact.first_name,
		]))
	}
	if contact.full_name() != before.full_name() {
		set_line(mut lines, 'FN', text_line('FN', contact.full_name()))
	}
	if contact.organization != before.organization {
		// The departments of the company follow its name.
		set_line(mut lines, 'ORG', fields_line('ORG', value_of(lines, 'ORG'), 1, [
			contact.organization,
		]))
	}
	if contact.job_title != before.job_title {
		set_line(mut lines, 'TITLE', text_line('TITLE', contact.job_title))
	}
	if contact.notes.trim_space() != before.notes.trim_space() {
		set_line(mut lines, 'NOTE', text_line('NOTE', contact.notes.trim_space()))
	}
	if contact.emails != before.emails {
		set_details(mut lines, 'EMAIL', contact.emails.map(Detail{it.label, it.address}))
	}
	if contact.phone_numbers != before.phone_numbers {
		set_details(mut lines, 'TEL', contact.phone_numbers.map(Detail{it.label, it.number}))
	}
}

fn unfold(line string) string {
	return line.replace('\n ', '').replace('\n\t', '')
}

fn card_property(line string) Property {
	return parse_line(unfold(line)) or { Property{} }
}

// value_of returns the raw value of a field, with its escaping.
fn value_of(lines []string, name string) string {
	for line in lines {
		p := card_property(line)
		if p.name.all_after_last('.') == name {
			return p.value.trim_space()
		}
	}
	return ''
}

// set_line replaces a field, or removes it if `line` is empty.
fn set_line(mut lines []string, name string, line string) {
	mut out := []string{cap: lines.len + 1}
	mut done := line == ''
	for current in lines {
		if card_property(current).name.all_after_last('.') != name {
			out << current
		} else if !done {
			out << line
			done = true
		}
	}
	if !done {
		out << line
	}
	lines = out.clone()
}

// fields_line rewrites the first fields of a value and keeps the following ones.
fn fields_line(name string, old string, count int, values []string) string {
	mut fields := raw_fields(old)
	for fields.len < count {
		fields << ''
	}
	for i, value in values {
		if unescape(fields[i]).trim_space() != value {
			fields[i] = escape(value)
		}
	}
	if name != 'N' && fields.all(it == '') {
		return ''
	}
	return fold('${name}:${fields.join(';')}')
}

// set_details brings the EMAIL or TEL lines in line with the input. An unchanged
// line keeps its parameters.
fn set_details(mut lines []string, name string, wanted []Detail) {
	card := Component{
		properties: lines.map(card_property(it))
	}
	mut found := map[int]Detail{}
	for i, p in card.properties {
		if p.name.all_after_last('.') == name && detail_value(p) != '' {
			found[i] = Detail{card.label(p, group_of(p)), detail_value(p)}
		}
	}
	// Identical lines first, then those with the same value, then the same label.
	mut owner := []int{len: wanted.len, init: -1}
	for pass in 0 .. 3 {
		for w, want in wanted {
			if owner[w] >= 0 {
				continue
			}
			for i, have in found {
				if i !in owner && (have == want || (pass == 1 && have.value == want.value)
					|| (pass == 2 && have.label == want.label)) {
					owner[w] = i
					break
				}
			}
		}
	}
	mut removed_labels := []string{}
	mut added := []string{}
	mut out := lines.clone()
	for i, have in found {
		w := owner.index(i)
		group := group_of(card.properties[i])
		if w < 0 {
			out[i] = ''
			removed_labels << group
		} else if wanted[w].value != have.value {
			out[i] = with_value(lines[i], wanted[w].value)
		} else if wanted[w].label != have.label {
			removed_labels << group
			line, title := with_label(lines[i], wanted[w].label, free_group(lines, added))
			out[i] = line
			if title != '' {
				added << title
			}
		}
	}
	for i, p in card.properties {
		if p.name.ends_with('.X-ABLABEL') && group_of(p) in removed_labels {
			out[i] = ''
		}
	}
	for w, want in wanted {
		if owner[w] < 0 {
			line, title := with_label('${name}:${escape(want.value)}', want.label, free_group(lines,
				added))
			added << line
			if title != '' {
				added << title
			}
		}
	}
	out << added
	lines = out.filter(it != '')
}

fn group_of(p Property) string {
	return if p.name.contains('.') { p.name.all_before_last('.') } else { '' }
}

// free_group finds an "itemN" prefix that is still unused.
fn free_group(lines []string, added []string) string {
	mut n := 1
	for {
		prefix := 'item${n}.'
		if !lines.any(it.to_lower().starts_with(prefix)) && !added.any(it.starts_with(prefix)) {
			return 'item${n}'
		}
		n++
	}
	return ''
}

fn with_value(line string, value string) string {
	head, old := split_line(unfold(line)) or { return line }
	mut kept := head.clone()
	if old.trim_space().starts_with('tel:') || old.trim_space().starts_with('mailto:') {
		kept = head.filter(!it.to_upper().starts_with('VALUE='))
	}
	return fold('${kept.join(';')}:${escape(value)}')
}

// with_label changes the category of a line. A custom label needs a second line,
// linked by a common prefix.
fn with_label(line string, label string, free string) (string, string) {
	head, value := split_line(unfold(line)) or { return line, '' }
	mut parts := [head[0]]
	for field in head[1..] {
		key := field.all_before('=').to_upper()
		if !field.contains('=') {
			if key.to_lower() !in label_kinds {
				parts << field
			}
		} else if key == 'TYPE' {
			kinds := field.all_after('=').trim('"').split(',').filter(it.trim_space().to_lower() !in label_kinds)
			if kinds.len > 0 {
				parts << 'TYPE=${kinds.join(',')}'
			}
		} else {
			parts << field
		}
	}
	mut title := ''
	if kind := label_types[label.to_lower()] {
		parts << 'TYPE=${kind}'
	} else if label != '' {
		mut group := free
		if parts[0].contains('.') {
			group = parts[0].all_before_last('.')
		} else {
			parts[0] = '${group}.${parts[0]}'
		}
		title = fold('${group}.X-ABLabel:${escape(label)}')
	}
	return fold('${parts.join(';')}:${value}'), title
}

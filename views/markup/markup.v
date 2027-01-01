module markup

import encoding.html

// esc escapes a text to insert it into HTML, including between quotes in an
// attribute. All external data (subject, name, body...) must go through it.
pub fn esc(text string) string {
	return html.escape(text, quote: true)
}

@[params]
pub struct FieldConfig {
pub:
	name        string @[required]
	label       string @[required]
	value       string
	placeholder string
	kind        string = 'text'
	disabled    bool
	autofocus   bool
}

// field produces a field and its visible label.
pub fn field(c FieldConfig) string {
	disabled := if c.disabled { ' disabled' } else { '' }
	focus := if c.autofocus { ' data-autofocus' } else { '' }
	return '<div class="field"><label for="${c.name}">${c.label}</label><input id="${c.name}" name="${c.name}" type="${c.kind}" value="${esc(c.value)}" placeholder="${esc(c.placeholder)}" autocomplete="off"${disabled}${focus}></div>'
}

pub fn textarea(name string, label string, value string) string {
	// HTML ignores the first line break: it protects the one in the text.
	return '<div class="field"><label for="${name}">${label}</label><textarea id="${name}" name="${name}" rows="4">\n${esc(value)}</textarea></div>'
}

// filter produces a field that filters, within the page, the items of `list_id`.
pub fn filter(id string, list_id string, label string) string {
	return '<div class="filter">${icon('search')}<input id="${id}" type="search" data-filter="${list_id}" data-keep aria-label="${label}" placeholder="${label}"></div>'
}

// search_box is the field of a search already made, to edit or run again.
pub fn search_box(id string, value string, label string) string {
	return '<div class="filter">${icon('search')}<input id="${id}" type="search" data-search data-keep aria-label="${label}" placeholder="${label}" value="${esc(value)}"></div>'
}

pub fn empty_state(icon_name string, title string, text string) string {
	return '<div class="empty">${icon(icon_name)}<h2>${title}</h2><p>${text}</p></div>'
}

// avatar shows the initials, with a stable hue for a given name.
pub fn avatar(name string) string {
	mut initials := ''
	mut hue := 0
	for word in name.fields() {
		if initials.runes().len < 2 {
			initials += word.runes()[0].str().to_upper()
		}
	}
	for c in name {
		hue = (hue * 31 + int(c)) % 360
	}
	return '<span class="avatar" style="--hue:${hue}" aria-hidden="true">${esc(initials)}</span>'
}

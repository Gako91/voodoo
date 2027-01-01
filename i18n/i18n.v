module i18n

import json2
import os

// Source strings are written in English in the code; each other language is a
// JSON file that maps them to their translation. To add a language, drop its
// file here and add a line to `languages`.

pub struct Language {
pub:
	code string // ISO 639-1
	name string // in the language itself
mut:
	texts map[string]string
	// Zero takes the singular in French, the plural in English.
	zero_is_singular bool
}

pub const languages = [
	Language{
		code: 'en'
		name: 'English'
	},
	Language{
		code:             'fr'
		name:             'Français'
		texts:            read_texts($embed_file('fr.json').to_string())
		zero_is_singular: true
	},
]

// Current is the index of the language in use. A single integer: background
// threads may read it while the user changes it.
@[heap]
struct Current {
mut:
	index int
}

const current = &Current{}

fn read_texts(source string) map[string]string {
	return json2.decode[map[string]string](source) or { panic('unreadable translation: ${err}') }
}

// use selects a language by its code, or the system's for any other value.
pub fn use(code string) {
	mut chosen := index_of(code)
	if chosen < 0 {
		chosen = index_of(system_language(os.environ()))
	}
	unsafe {
		mut c := current
		c.index = if chosen < 0 { 0 } else { chosen }
	}
}

// code returns the code of the language in use.
pub fn code() string {
	return languages[current.index].code
}

fn index_of(code string) int {
	for i, language in languages {
		if language.code == code {
			return i
		}
	}
	return -1
}

// system_language reads "fr" from "fr_FR.UTF-8".
fn system_language(environment map[string]string) string {
	for name in ['LC_ALL', 'LC_MESSAGES', 'LANG'] {
		value := environment[name]
		if value != '' {
			return value.all_before('.').all_before('_').all_before('-').to_lower()
		}
	}
	return ''
}

// tr translates `text`, then replaces {0}, {1}… with `args`. The text must be a
// literal, so that the tests can check that every translation exists.
pub fn tr(text string, args ...string) string {
	return fill(languages[current.index].texts[text] or { text }, args)
}

// trn picks the singular or the plural for `n`, which replaces {0}; `args`
// start at {1}.
pub fn trn(n int, one string, many string, args ...string) string {
	language := languages[current.index]
	is_singular := n == 1 || (n == 0 && language.zero_is_singular)
	mut values := [n.str()]
	values << args
	text := if is_singular { one } else { many }
	return fill(language.texts[text] or { text }, values)
}

// mark flags a literal that is translated later, by tr(variable).
pub fn mark(text string) string {
	return text
}

// fill replaces the placeholders in one pass: a value may itself contain "{1}".
fn fill(text string, args []string) string {
	if args.len == 0 {
		return text
	}
	mut out := []u8{cap: text.len}
	for i := 0; i < text.len; i++ {
		if text[i] == `{` && i + 2 < text.len && text[i + 2] == `}` && text[i + 1].is_digit() {
			index := int(text[i + 1] - `0`)
			if index < args.len {
				out << args[index].bytes()
				i += 2
				continue
			}
		}
		out << text[i]
	}
	return out.bytestr()
}

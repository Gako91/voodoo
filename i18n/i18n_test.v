module i18n

import os

fn test_text_and_plural() {
	assert tr('Hello {0}, {1}', 'a {1}', 'b') == 'Hello a {1}, b'
	assert tr('Set {x} {2}', 'a') == 'Set {x} {2}'
	assert trn(0, '{0} message', '{0} messages') == '0 messages'
	assert trn(1, '{0} message', '{0} messages') == '1 message'
	assert trn(2, '{0} message in {1}', '{0} messages in {1}', 'Inbox') == '2 messages in Inbox'
}

fn test_language_choice() {
	defer {
		use('en')
	}
	assert code() == 'en'
	use('fr')
	assert code() == 'fr'
	assert trn(0, '{0} zzz', '{0} zzzs') == '0 zzz', 'French uses the singular for zero'
	assert system_language({
		'LANG': 'fr_FR.UTF-8'
	}) == 'fr'
	assert system_language({
		'LANG':   'fr_FR.UTF-8'
		'LC_ALL': 'C'
	}) == 'c'
	assert system_language({}) == ''
}

// literals reads the strings given to tr, trn and mark in a source file.
fn literals(source string) []string {
	mut found := []string{}
	for name, count in {
		'tr(':   1
		'trn(':  2
		'mark(': 1
	} {
		mut parts := source.split('i18n.${name}')
		parts.delete(0)
		for part in parts {
			mut rest := part
			if name == 'trn(' {
				rest = after_first_argument(rest)
			}
			for _ in 0 .. count {
				rest = rest.trim_left(' \t\n,')
				if rest == '' || rest[0] !in [`'`, `"`] {
					break // a variable, whose literals carry mark()
				}
				text, end := read_literal(rest)
				found << text
				rest = rest[end..]
			}
		}
	}
	return found
}

fn after_first_argument(source string) string {
	mut depth := 0
	for i, c in source {
		if c in [`(`, `[`] {
			depth++
		} else if c in [`)`, `]`] {
			depth--
		} else if c == `,` && depth == 0 {
			return source[i + 1..]
		}
	}
	return ''
}

fn read_literal(source string) (string, int) {
	mut out := []u8{}
	for i := 1; i < source.len; i++ {
		if source[i] == source[0] {
			return out.bytestr(), i + 1
		}
		if source[i] == `\\` {
			i++
			out << if source[i] == `n` { `\n` } else { source[i] }
		} else {
			out << source[i]
		}
	}
	return out.bytestr(), source.len
}

fn placeholders(text string) []string {
	mut found := []string{}
	for i in 0 .. 10 {
		if text.contains('{${i}}') {
			found << i.str()
		}
	}
	return found
}

fn test_every_text_is_translated() {
	root := os.dir(os.dir(@FILE))
	mut used := map[string]string{}
	for path in os.walk_ext(root, '.v') {
		if path.ends_with('_test.v') || path.contains('/i18n/') || path.contains('/.') {
			continue
		}
		for text in literals(os.read_file(path)!) {
			used[text] = path.all_after(root)
		}
	}
	for language in languages[1..] {
		mut problems := []string{}
		for text, path in used {
			translation := language.texts[text] or {
				problems << 'missing (${path}): ${text}'
				continue
			}
			if placeholders(translation) != placeholders(text) {
				problems << 'different placeholders: ${text}'
			}
		}
		for text, _ in language.texts {
			if text !in used {
				problems << 'unused: ${text}'
			}
		}
		assert problems.len == 0, '${language.code}.json\n' + problems.join('\n')
	}
}

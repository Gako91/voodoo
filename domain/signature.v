module domain

// tidy_signature garde les espaces en début de ligne, mais pas les lignes vides autour.
fn tidy_signature(raw string) string {
	return raw.replace('\r\n', '\n').trim_right(' \t\n').trim_left('\n')
}

// sign écrit la signature dans le message, avant la citation s'il y en a une, ou
// y remplace celle du compte précédent. Une signature retouchée ou retirée par
// l'utilisateur n'est plus reconnue : le texte reste alors tel quel.
pub fn (mut d Draft) sign(text string) {
	// Dans une réponse, « -- » ferait prendre la citation pour la signature.
	block := if text == '' || d.quote_start != '' { text } else { '-- \n${text}' }
	quote := d.quote_index()
	if d.signature != '' {
		at := line_index(d.body[..quote], d.signature) or { return }
		mut rest := d.body[at + d.signature.len..]
		if block == '' {
			rest = rest.trim_left('\n')
		}
		d.body = d.body[..at] + block + rest
	} else if block != '' {
		before := d.body[..quote].trim_right('\n')
		after := d.body[quote..]
		d.body = before + '\n\n' + block + if after == '' { '' } else { '\n\n' + after }
	}
	d.signature = block
}

// quote_index est la fin du texte de l'utilisateur : le début de la citation, ou
// la fin du message.
fn (d Draft) quote_index() int {
	if d.quote_start == '' {
		return d.body.len
	}
	return d.body.index(d.quote_start) or { d.body.len }
}

// line_index trouve le dernier passage de `text` formé de lignes entières : une
// signature courte peut aussi apparaître dans une phrase.
fn line_index(body string, text string) ?int {
	mut end := body.len
	for {
		at := body[..end].last_index(text) or { return none }
		after := at + text.len
		if (at == 0 || body[at - 1] == `\n`) && (after == body.len || body[after] == `\n`) {
			return at
		}
		end = after - 1
	}
	return none
}

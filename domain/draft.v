module domain

import net.mail

// Au-delà, la plupart des serveurs refusent le message.
pub const max_attachments_bytes = i64(25 * 1024 * 1024)

// Draft est un message en cours de rédaction, tel que saisi.
pub struct Draft {
pub mut:
	account_id string
	to         string
	cc         string
	bcc        string
	subject    string
	body       string
	// Fichiers lus à l'envoi, à l'emplacement `local_path` ou dans le message transféré.
	attachments []Attachment
	// Réponse : identifiants du message d'origine et de ceux qui le précèdent.
	in_reply_to string
	references  []string
	// Signature telle qu'écrite dans `body`, et première ligne du message cité.
	signature   string
	quote_start string
}

// is_empty ignore ce que l'utilisateur n'a pas écrit : le compte, le message
// d'origine et la signature.
pub fn (d Draft) is_empty() bool {
	return d.to == '' && d.cc == '' && d.bcc == '' && d.subject == ''
		&& d.body.trim_space() in ['', d.signature.trim_space()] && d.attachments.len == 0
}

// to_email valide le brouillon et le convertit en e-mail envoyé par `account`.
pub fn (d Draft) to_email(account Account) !Email {
	to := parse_addresses('À', d.to)!
	cc := parse_addresses('Cc', d.cc)!
	bcc := parse_addresses('Cci', d.bcc)!
	if to.len + cc.len + bcc.len == 0 {
		return error('Indiquez au moins un destinataire')
	}
	return Email{
		account_id:  account.id
		from:        EmailAddress{
			name:    account.name
			address: account.email_address
		}
		to:          to
		cc:          cc
		bcc:         bcc
		subject:     d.subject.trim_space()
		body_text:   d.body
		attachments: d.attachments
		in_reply_to: d.in_reply_to
		references:  d.references
	}
}

// parse_addresses lit une liste séparée par des virgules, noms affichés compris.
fn parse_addresses(field string, raw string) ![]EmailAddress {
	list := raw.trim(' ,\t\r\n')
	if list == '' {
		return []
	}
	parsed := mail.parse_address_list(list) or {
		return error('Adresse invalide dans le champ ${field}')
	}
	return parsed.map(EmailAddress{
		name:    it.name
		address: it.address
	})
}

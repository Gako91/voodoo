module ical

import domain

// read_contact lit une fiche vCard (RFC 6350, et 3.0). Les groupes de contacts
// sont ignorés, comme les photos.
pub fn read_contact(source string) ?domain.Contact {
	card := parse(source).children.filter(it.name == 'VCARD')[0] or { return none }
	mut contact := domain.Contact{}
	mut full_name := ''
	mut notes := []string{}
	for p in card.properties {
		// « item1.EMAIL » : le préfixe relie la propriété à son libellé.
		group := group_of(p)
		value := unescape(p.value).trim_space()
		if value == '' {
			continue
		}
		match p.name.all_after_last('.') {
			'KIND', 'X-ADDRESSBOOKSERVER-KIND' {
				if value.to_lower() == 'group' {
					return none
				}
			}
			'UID' { contact.vcard_uid = value }
			'FN' {
				if full_name == '' {
					full_name = value.fields().join(' ')
				}
			}
			'N' {
				parts := split_value(p.value)
				contact.last_name = part(parts, 0)
				contact.first_name = part(parts, 1)
				contact.middle_name = part(parts, 2)
			}
			'NICKNAME' { contact.nickname = value }
			'ORG' { contact.organization = part(split_value(p.value), 0) }
			'TITLE' { contact.job_title = value }
			'NOTE' { notes << value }
			'EMAIL' {
				contact.emails << domain.ContactEmail{
					label:   card.label(p, group)
					address: detail_value(p)
				}
			}
			'TEL' {
				contact.phone_numbers << domain.PhoneNumber{
					label:  card.label(p, group)
					number: detail_value(p)
				}
			}
			'ADR' {
				parts := split_value(p.value)
				street := [part(parts, 2), part(parts, 1), part(parts, 0)]
				address := domain.Address{
					label:       card.label(p, group)
					street:      street.filter(it != '').join('\n')
					city:        part(parts, 3)
					state:       part(parts, 4)
					postal_code: part(parts, 5)
					country:     part(parts, 6)
				}
				if parts.any(it.trim_space() != '') {
					contact.addresses << address
				}
			}
			else {}
		}
	}
	contact.notes = notes.join('\n\n')
	if contact.first_name == '' && contact.last_name == '' && full_name != ''
		&& full_name != contact.full_name() {
		contact.last_name = full_name
	}
	return contact
}

// detail_value lit une adresse ou un numéro, parfois écrit comme un lien.
fn detail_value(p Property) string {
	return unescape(p.value).trim_space().trim_string_left('mailto:').trim_string_left('tel:')
}

// split_value sépare les champs d'une valeur et retire les protections.
fn split_value(value string) []string {
	return raw_fields(value).map(unescape(it))
}

fn raw_fields(value string) []string {
	mut fields := []string{}
	mut start := 0
	for i := 0; i < value.len; i++ {
		if value[i] == `\\` {
			i++
		} else if value[i] == `;` {
			fields << value[start..i]
			start = i + 1
		}
	}
	fields << value[start..]
	return fields
}

fn part(fields []string, index int) string {
	return (fields[index] or { '' }).trim_space()
}

const label_kinds = ['fax', 'cell', 'mobile', 'iphone', 'work', 'home', 'other']

// label traduit la catégorie d'une coordonnée ; un libellé libre est gardé.
fn (card Component) label(p Property, group string) string {
	if group != '' {
		custom := card.text('${group}.X-ABLABEL')
		if custom != '' {
			// Apple écrit ses propres catégories « _$!<Work>!$_ ».
			name := custom.trim_string_left('_\$!<').trim_string_right('>!\$_')
			known := known_label([name.to_lower()])
			return if known == '' { name } else { known }
		}
	}
	// vCard 2.1 écrit « TEL;WORK », sans « TYPE= ».
	mut kinds := p.params['TYPE'].to_lower().split(',').map(it.trim_space())
	for name, _ in p.params {
		kinds << name.to_lower()
	}
	return known_label(kinds)
}

fn known_label(kinds []string) string {
	for kind, label in {
		'fax':    'Fax'
		'cell':   domain.phone_mobile
		'mobile': domain.phone_mobile
		'iphone': domain.phone_mobile
		'work':   domain.phone_work
		'home':   domain.phone_home
		'other':  'Autre'
	} {
		if kind in kinds {
			return label
		}
	}
	return ''
}

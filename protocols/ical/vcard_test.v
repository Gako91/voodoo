module ical

import domain

fn vcard(lines string) string {
	return 'BEGIN:VCARD\r\nVERSION:3.0\r\n${lines.replace('\n', '\r\n')}\r\nEND:VCARD\r\n'
}

fn test_contact_from_a_phone() {
	contact := read_contact(vcard('N:Martin\\; dit Zo;Zoé;Anne;;
FN:Zoé Martin
NICKNAME:Zozo
ORG:Café & fils\\, Lyon;Salle
TITLE:Gérante
UID:abc-1
item1.EMAIL;type=INTERNET;type=pref:zoe@example.com
item1.X-ABLabel:_\$!<Work>!\$_
item2.EMAIL:club@example.com
item2.X-ABLabel:Club de voile
EMAIL;TYPE=home:maison@example.com
TEL;type=CELL;type=VOICE:+33 6 01
TEL;VALUE=uri;TYPE="voice,work":tel:+33-4-02
TEL;WORK;FAX:03
item3.ADR;type=HOME:;Bât. B;1 rue Haute;Lyon;Rhône;69000;France
ADR:;;;;;;
NOTE:Ligne 1\\nLigne 2 tr
 ès longue
PHOTO;ENCODING=b;TYPE=JPEG:AAAA
 BBBB')) or { panic('fiche illisible') }
	assert contact == domain.Contact{
		first_name:    'Zoé'
		last_name:     'Martin; dit Zo'
		middle_name:   'Anne'
		nickname:      'Zozo'
		organization:  'Café & fils, Lyon'
		job_title:     'Gérante'
		vcard_uid:     'abc-1'
		notes:         'Ligne 1\nLigne 2 très longue'
		emails:        [
			domain.ContactEmail{'Travail', 'zoe@example.com'},
			domain.ContactEmail{'Club de voile', 'club@example.com'},
			domain.ContactEmail{'Domicile', 'maison@example.com'},
		]
		phone_numbers: [
			domain.PhoneNumber{'Mobile', '+33 6 01'},
			domain.PhoneNumber{'Travail', '+33-4-02'},
			domain.PhoneNumber{'Fax', '03'},
		]
		addresses:     [
			domain.Address{
				label:       'Domicile'
				street:      '1 rue Haute\nBât. B'
				city:        'Lyon'
				state:       'Rhône'
				postal_code: '69000'
				country:     'France'
			},
		]
	}
}

fn test_contact_without_split_name() {
	person := read_contact(vcard('FN:Zoé  Martin\nN:;;;;')) or { panic('illisible') }
	assert person.full_name() == 'Zoé Martin'
	company := read_contact(vcard('FN:Café\nORG:Café')) or { panic('illisible') }
	assert company.last_name == '' && company.full_name() == 'Café'
}

fn test_groups_and_other_files_are_ignored() {
	for source in [vcard('FN:Amis\nKIND:group'), vcard('FN:Amis\nX-ADDRESSBOOKSERVER-KIND:group'),
		'', 'BEGIN:VCALENDAR\nEND:VCALENDAR'] {
		assert read_contact(source) == none
	}
}

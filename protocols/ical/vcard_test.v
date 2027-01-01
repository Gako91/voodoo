module ical

import domain

fn vcard(lines string) string {
	return 'BEGIN:VCARD\r\nVERSION:3.0\r\n${lines.replace('\n', '\r\n')}\r\nEND:VCARD\r\n'
}

fn test_contact_from_a_phone() {
	contact := read_contact(vcard('N:Martin\\; aka Zo;Zoé;Anne;;
FN:Zoé Martin
NICKNAME:Zozo
ORG:Café & sons\\, Lyon;Room
TITLE:Manager
UID:abc-1
item1.EMAIL;type=INTERNET;type=pref:zoe@example.com
item1.X-ABLabel:_\$!<Work>!\$_
item2.EMAIL:club@example.com
item2.X-ABLabel:Sailing club
EMAIL;TYPE=home:house@example.com
TEL;type=CELL;type=VOICE:+33 6 01
TEL;VALUE=uri;TYPE="voice,work":tel:+33-4-02
TEL;WORK;FAX:03
item3.ADR;type=HOME:;Bât. B;1 rue Haute;Lyon;Rhône;69000;France
ADR:;;;;;;
NOTE:Line 1\\nLine 2 at the ca
 fé
PHOTO;ENCODING=b;TYPE=JPEG:AAAA
 BBBB')) or { panic('unreadable card') }
	assert contact == domain.Contact{
		first_name:    'Zoé'
		last_name:     'Martin; aka Zo'
		middle_name:   'Anne'
		nickname:      'Zozo'
		organization:  'Café & sons, Lyon'
		job_title:     'Manager'
		vcard_uid:     'abc-1'
		notes:         'Line 1\nLine 2 at the café'
		emails:        [
			domain.ContactEmail{'Work', 'zoe@example.com'},
			domain.ContactEmail{'Sailing club', 'club@example.com'},
			domain.ContactEmail{'Home', 'house@example.com'},
		]
		phone_numbers: [
			domain.PhoneNumber{'Mobile', '+33 6 01'},
			domain.PhoneNumber{'Work', '+33-4-02'},
			domain.PhoneNumber{'Fax', '03'},
		]
		addresses:     [
			domain.Address{
				label:       'Home'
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
	person := read_contact(vcard('FN:Zoé  Martin\nN:;;;;')) or { panic('unreadable') }
	assert person.full_name() == 'Zoé Martin'
	company := read_contact(vcard('FN:Café\nORG:Café')) or { panic('unreadable') }
	assert company.last_name == '' && company.full_name() == 'Café'
}

fn test_groups_and_other_files_are_ignored() {
	for source in [vcard('FN:Friends\nKIND:group'),
		vcard('FN:Friends\nX-ADDRESSBOOKSERVER-KIND:group'), '', 'BEGIN:VCALENDAR\nEND:VCALENDAR'] {
		assert read_contact(source) == none
	}
}

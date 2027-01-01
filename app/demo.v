module app

import domain
import i18n
import storage
import time

// load_demo fills the database with made-up data, to discover the interface.
// Only use it with an in-memory database.
pub fn (mut a App) load_demo() ! {
	now := time.now()
	today := time.new(year: now.year, month: now.month, day: now.day)
	a.save_account(domain.Account{
		id:            'demo'
		name:          'Camille Martin'
		email_address: 'camille@example.com'
		outgoing:      domain.ServerConfig{
			host:     'smtp.example.com'
			port:     465
			security: .ssl_tls
		}
		created_at:    now
		updated_at:    now
	})!
	a.state.set_status('')
	mut folders := storage.new_folder_repository(&a.db)
	for id, name in {
		'inbox':   'INBOX'
		'sent':    i18n.tr('Sent')
		'drafts':  i18n.tr('Drafts')
		'archive': i18n.tr('Archive')
		'trash':   i18n.tr('Trash')
	} {
		folders.save_folder(domain.Folder{
			id:          id
			account_id:  'demo'
			name:        name
			folder_type: domain.FolderType.from_string(id) or { domain.FolderType.custom }
			remote_path: name
		})!
	}
	folders.save_folder(domain.Folder{ id: 'projects', account_id: 'demo', name: i18n.tr('Projects / Workshop'), folder_type: .custom, remote_path: 'Projects' })!
	mut mails := storage.new_mail_repository(&a.db)
	for i, m in [
		['Alexandre Morel', 'alex@example.com', i18n.tr('Project update'),
			i18n.tr('Hello,\n\nThe new interface is online. Could you review it before Thursday?\n\nStill open:\n- the calendar view\n- the keyboard shortcuts\n\nThanks,\nAlexandre')],
		[i18n.tr('The Voodoo team'), 'welcome@example.com', i18n.tr('Getting started with Voodoo'),
			i18n.tr('Your mail client is ready.\n\nPress N to write a message, or / to filter a list.')],
		['Marie Lambert', 'marie@example.com', i18n.tr('Lunch on Friday?'),
			i18n.tr('Hi,\n\nShall we meet around 12:30 at the usual place?\n\nMarie')],
		[i18n.tr('Public library'), 'loans@example.com', i18n.tr('Two items to return'),
			i18n.tr('Your loans are due in five days.')],
		['Nadia Benali', 'nadia@example.com', i18n.tr('Weekend photos'),
			i18n.tr('Hi there,\n\nHere are the photos of the hike. The one of the mountain pass is my favorite.\n\nNadia')],
		['Jean Dupont', 'jean@example.com', i18n.tr('Architecture review'),
			i18n.tr('Hello,\n\nI have reviewed the document. Two remarks about storage, the rest looks fine to me.')],
		[i18n.tr('Lyon-Part-Dieu station'), 'tickets@example.com', i18n.tr('Your ticket to Lyon'),
			i18n.tr('Your ticket is confirmed. Please be on the platform two minutes before departure.')],
		['Atelier Nord', 'accounting@example.com', i18n.tr('December invoice'),
			i18n.tr('Hello,\n\nPlease find the invoice attached.\n\nBest regards')],
		['Marie Lambert', 'marie@example.com', i18n.tr('Re: Reading notes'),
			i18n.tr('Thanks for the notes! I will give you the book back on Friday.')],
		[i18n.tr('Neighborhood association'), 'contact@example.com', i18n.tr('January meeting'),
			i18n.tr('The next meeting will take place in the village hall. Anyone can suggest a topic.')],
	] {
		mails.save_email(domain.Email{
			id:          'demo-${i}'
			account_id:  'demo'
			folder_id:   'inbox'
			to:          [domain.EmailAddress{'Camille Martin', 'camille@example.com'}]
			from:        domain.EmailAddress{m[0], m[1]}
			subject:     m[2]
			body_text:   m[3]
			attachments: if i in [4, 7] {
				[domain.Attachment{
					id:         '2'
					filename:   if i == 4 {
						'photos.zip'
					} else {
						i18n.tr('invoice.pdf')
					}
					size_bytes: 184_000 * i
				}]
			} else {
				[]
			}
			date:        now.add(-i * 19 * time.hour)
			is_read:     i > 1
			created_at:  now
		})!
	}
	mut contacts := storage.new_contact_repository(&a.db)
	for i, c in [
		['Alexandre', 'Morel', 'Atelier Nord', i18n.tr('Project manager'), 'alex@example.com'],
		['Marie', 'Lambert', i18n.tr('V Laboratory'), i18n.tr('Researcher'), 'marie@example.com'],
		['Jean', 'Dupont', 'Voodoo Tech', i18n.tr('Software architect'), 'jean@example.com'],
		['Nadia', 'Benali', '', '', 'nadia@example.com'],
	] {
		contacts.save_contact(domain.Contact{
			id:            'demo-${i}'
			account_id:    local_id
			first_name:    c[0]
			last_name:     c[1]
			organization:  c[2]
			job_title:     c[3]
			emails:        [domain.ContactEmail{ label: domain.phone_work, address: c[4] }]
			phone_numbers: [domain.PhoneNumber{ label: domain.phone_mobile, number: '06 00 00 00 0${i}' }]
			created_at:    now
			updated_at:    now
		})!
	}
	mut events := storage.new_calendar_repository(&a.db)
	for i, e in [
		[i18n.tr('Team meeting'), i18n.tr('Room V'), '0', '10', '1'],
		[i18n.tr('Lunch with Marie'), i18n.tr('City center'), '1', '12', '1'],
		[i18n.tr('Version 0.1 review'), i18n.tr('Online'), '3', '15', '2'],
		[i18n.tr('Free software fair'), 'Lyon', '-6', '9', '56'],
	] {
		start := today.add_days(e[2].int()).add(e[3].int() * time.hour)
		events.save_event(domain.Event{
			id:          'demo-${i}'
			uid:         'demo-${i}'
			calendar_id: local_id
			title:       e[0]
			location:    e[1]
			start_time:  start
			end_time:    start.add(e[4].int() * time.hour)
			status:      .confirmed
			created_at:  now
			updated_at:  now
		})!
	}
	a.reload_view()!
}

module app

import domain
import storage
import time

// load_demo remplit la base de données fictives, pour découvrir l'interface.
// À n'utiliser qu'avec une base en mémoire.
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
		'sent':    'Envoyés'
		'drafts':  'Brouillons'
		'archive': 'Archives'
		'trash':   'Corbeille'
	} {
		folders.save_folder(domain.Folder{
			id:          id
			account_id:  'demo'
			name:        name
			folder_type: domain.FolderType.from_string(id) or { domain.FolderType.custom }
			remote_path: name
		})!
	}
	folders.save_folder(domain.Folder{ id: 'projets', account_id: 'demo', name: 'Projets / Atelier', folder_type: .custom, remote_path: 'Projets' })!
	mut mails := storage.new_mail_repository(&a.db)
	for i, m in [
		['Alexandre Morel', 'alex@example.com', 'Mise à jour du projet',
			'Bonjour,\n\nLa nouvelle interface est en ligne. Peux-tu la relire avant jeudi ?\n\nLes points encore ouverts :\n- la vue calendrier\n- les raccourcis clavier\n\nMerci,\nAlexandre'],
		['Équipe Voodoo', 'bienvenue@example.com', 'Bienvenue sur Voodoo',
			'Votre client de messagerie est prêt.\n\nAppuyez sur N pour écrire un message, ou sur / pour filtrer une liste.'],
		['Marie Lambert', 'marie@example.com', 'Déjeuner vendredi ?',
			"Salut,\n\nOn se retrouve vers 12 h 30 à l'endroit habituel ?\n\nMarie"],
		['Bibliothèque municipale', 'pret@example.com', 'Deux documents à rendre',
			'Vos emprunts arrivent à échéance dans cinq jours.'],
		['Nadia Benali', 'nadia@example.com', 'Photos du week-end',
			'Coucou,\n\nVoici les photos de la randonnée. Celle du col est ma préférée.\n\nNadia'],
		['Jean Dupont', 'jean@example.com', "Relecture de l'architecture",
			"Bonjour,\n\nJ'ai relu le document. Deux remarques sur le stockage, le reste me convient."],
		['Gare de Lyon-Part-Dieu', 'billets@example.com', 'Votre billet pour Lyon',
			'Votre billet est confirmé. Présentez-vous sur le quai deux minutes avant le départ.'],
		['Atelier Nord', 'compta@example.com', 'Facture de décembre',
			'Bonjour,\n\nVous trouverez la facture en pièce jointe.\n\nCordialement'],
		['Marie Lambert', 'marie@example.com', 'Re: Notes de lecture',
			'Merci pour les notes ! Je te rends le livre vendredi.'],
		['Association du quartier', 'contact@example.com', 'Réunion de janvier',
			'La prochaine réunion aura lieu à la salle des fêtes. Chacun peut proposer un sujet.'],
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
						'facture.pdf'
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
		['Alexandre', 'Morel', 'Atelier Nord', 'Chef de projet', 'alex@example.com'],
		['Marie', 'Lambert', 'Laboratoire V', 'Chercheuse', 'marie@example.com'],
		['Jean', 'Dupont', 'Voodoo Tech', 'Architecte logiciel', 'jean@example.com'],
		['Nadia', 'Benali', '', '', 'nadia@example.com'],
	] {
		contacts.save_contact(domain.Contact{
			id:            'demo-${i}'
			account_id:    local_id
			first_name:    c[0]
			last_name:     c[1]
			organization:  c[2]
			job_title:     c[3]
			emails:        [domain.ContactEmail{ label: 'Travail', address: c[4] }]
			phone_numbers: [domain.PhoneNumber{ label: 'Mobile', number: '06 00 00 00 0${i}' }]
			created_at:    now
			updated_at:    now
		})!
	}
	mut events := storage.new_calendar_repository(&a.db)
	for i, e in [
		['Point équipe', 'Salle V', '0', '10', '1'],
		['Déjeuner avec Marie', 'Centre-ville', '1', '12', '1'],
		['Revue de la version 0.1', 'En ligne', '3', '15', '2'],
		['Salon du logiciel libre', 'Lyon', '-6', '9', '56'],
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

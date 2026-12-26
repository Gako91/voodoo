module app

import domain
import os
import storage

fn signed_app(path string) !App {
	mut a := new_application(path)!
	for id, signature in {
		'a': 'Jean'
		'b': 'Jean Dupont\nAtelier Nord'
		'c': ''
	} {
		a.save_account(domain.Account{
			id:            id
			email_address: '${id}@x.fr'
			outgoing:      domain.ServerConfig{ host: 'smtp.x.fr', port: 465, security: .ssl_tls }
			signature:     signature
		})!
	}
	return a
}

fn test_signature_is_kept_with_the_account() {
	path := os.join_path(os.vtmp_dir(), 'voodoo_signature_${os.getpid()}.db')
	defer {
		for name in [path, path + '-wal', path + '-shm'] {
			os.rm(name) or {}
		}
	}
	mut a := signed_app(path)!
	a.handle('edit_account_b')
	assert a.state.account_form.signature == 'Jean Dupont\nAtelier Nord'
	a.apply_fields({
		'account_signature': '\n  Jean 🎉\r\nNord \n\n'
	})
	base := a.state.account('b') or { panic('compte attendu') }
	a.save_account(a.state.account_form.apply(base)!)!
	// Un compte Google ou Microsoft aussi.
	other := domain.Account{
		id:       'g'
		provider: .google
	}
	a.save_account(domain.AccountForm{ signature: 'Zoé\n' }.apply(other)!)!
	a.close()
	a = new_application(path)!
	defer {
		a.close()
	}
	assert (a.state.account('b') or { panic('b') }).signature == '  Jean 🎉\nNord'
	assert (a.state.account('g') or { panic('g') }).signature == 'Zoé'
}

fn test_new_message_follows_its_sender() {
	mut a := signed_app(':memory:')!
	defer {
		a.close()
	}
	a.handle('btn_compose')
	assert a.state.draft.body == '\n\n-- \nJean'
	assert a.state.draft.is_empty(), 'une signature seule ne fait pas un brouillon'
	a.apply_fields({
		'compose_from': 'c'
		'compose_body': a.state.draft.body
	})
	assert a.state.draft.body.trim_space() == '' && a.state.draft.is_empty()
	a.apply_fields({
		'compose_from': 'a'
		'compose_body': 'Bonjour,\nJean\n'
	})
	assert a.state.draft.body == 'Bonjour,\nJean\n\n-- \nJean'
	a.apply_fields({
		'compose_from': 'b'
		'compose_body': a.state.draft.body
	})
	assert a.state.draft.body == 'Bonjour,\nJean\n\n-- \nJean Dupont\nAtelier Nord'

	// Le compte supprimé emporte sa signature.
	a.remove_account('b')!
	assert a.state.draft.body == 'Bonjour,\nJean\n\n-- \nJean'

	// Signature retouchée : elle appartient désormais au texte.
	a.apply_fields({
		'compose_from': 'c'
		'compose_body': 'Bonjour\n\n-- \nJeannot'
	})
	assert a.state.draft.body == 'Bonjour\n\n-- \nJeannot'
	a.handle('btn_discard_draft')
	assert a.state.draft == domain.Draft{}
}

fn test_reply_is_signed_before_the_quote() {
	mut a := signed_app(':memory:')!
	defer {
		a.close()
	}
	mut folders := storage.new_folder_repository(&a.db)
	folders.save_folder(domain.Folder{ id: 'in', account_id: 'a', folder_type: .inbox })!
	mut mails := storage.new_mail_repository(&a.db)
	mails.save_email(domain.Email{
		id:         'm'
		account_id: 'a'
		folder_id:  'in'
		subject:    'Devis'
		from:       domain.EmailAddress{'Paul', 'paul@x.fr'}
		body_text:  'Bonjour\nJean'
	})!
	a.reload_folders()!
	a.handle('folder_in')
	a.handle('email_m')
	a.handle('btn_reply')
	quote := 'Paul a écrit :\n> Bonjour\n> Jean'
	assert a.state.draft.body == '\n\nJean\n\n${quote}'
	for id, signature in {
		'b': 'Jean Dupont\nAtelier Nord\n\n'
		'c': ''
		'a': 'Jean\n\n'
	} {
		a.apply_fields({
			'compose_from': id
			'compose_body': a.state.draft.body
		})
		assert a.state.draft.body == '\n\n${signature}${quote}'
	}
	a.handle('btn_discard_draft')

	// Dans un transfert, le texte d'origine n'est pas marqué ligne à ligne.
	a.handle('email_m')
	a.handle('btn_forward')
	assert a.state.draft.body.starts_with('\n\nJean\n\n${forward_intro}\n')
	a.apply_fields({
		'compose_from': 'b'
		'compose_body': a.state.draft.body
	})
	assert a.state.draft.body.starts_with('\n\nJean Dupont\nAtelier Nord\n\n${forward_intro}\n')
	assert a.state.draft.body.ends_with('\n\nBonjour\nJean')
}

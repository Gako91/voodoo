module services

import domain
import security

struct NoCredentials {}

fn (c NoCredentials) set(_ string, _ string) ! {}

fn (c NoCredentials) get(_ string) !string {
	return error('trousseau consulté')
}

fn (c NoCredentials) delete(_ string) ! {}

fn account(smtp_host string, imap_host string) domain.Account {
	return domain.Account{
		id:       'acc'
		incoming: domain.ServerConfig{
			host: imap_host
		}
		outgoing: domain.ServerConfig{
			host: smtp_host
		}
	}
}

fn test_copy_is_skipped_when_useless() {
	credentials := security.CredentialStore(NoCredentials{})
	email := domain.Email{
		from: domain.EmailAddress{'', 'moi@example.com'}
	}
	// Le serveur garde déjà une copie, ou le compte ne fait qu'envoyer.
	save_sent_copy(account('SMTP.gmail.com', 'imap.gmail.com'), email, credentials)!
	save_sent_copy(account('smtp.example.com', ''), email, credentials)!
	save_sent_copy(account('smtp.example.com', 'imap.example.com'), email, credentials) or {
		assert err.msg() == 'trousseau consulté'
		return
	}
	assert false, 'une copie était attendue'
}

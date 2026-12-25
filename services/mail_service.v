module services

import domain
import protocols.smtp
import security

// send_draft envoie le brouillon avec le mot de passe gardé au trousseau.
// L'appel est bloquant : ne pas l'exécuter dans le thread de l'interface.
pub fn send_draft(account domain.Account, draft domain.Draft, credentials security.CredentialStore) ! {
	email := draft.to_email(account)!
	password := credentials.get(security.smtp_key(account.id))!
	mut client := smtp.new_smtp_client(account.outgoing)
	client.send(email, password)!
}

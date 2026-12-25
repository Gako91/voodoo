module services

import domain
import protocols.smtp
import security
import sync_engine

// Ces appels sont bloquants : ne pas les exécuter dans le thread de l'interface.

// send_draft envoie le brouillon avec le mot de passe gardé au trousseau.
pub fn send_draft(account domain.Account, draft domain.Draft, credentials security.CredentialStore) ! {
	email := draft.to_email(account)!
	password := credentials.get(security.account_key(account.id))!
	mut client := smtp.new_smtp_client(account.outgoing)
	client.send(email, password)!
}

// receive_mail lit le courrier d'un compte, sans rien modifier sur le serveur.
pub fn receive_mail(request sync_engine.MailRequest, credentials security.CredentialStore) !domain.AccountSnapshot {
	password := credentials.get(security.account_key(request.account.id))!
	return sync_engine.fetch_mail(request, password)!
}

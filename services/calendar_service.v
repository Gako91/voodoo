module services

import domain
import security
import sync_engine

// receive_calendars lit les agendas d'un compte, sans rien modifier sur le
// serveur. L'appel est bloquant.
pub fn receive_calendars(request sync_engine.CalendarRequest, credentials security.CredentialStore, mut errors []string) !domain.CalendarSnapshot {
	password := credentials.get(security.account_key(request.account.id))!
	return sync_engine.fetch_calendars(request, password, mut errors)!
}

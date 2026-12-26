module services

import domain
import sync_engine

// receive_calendars lit les agendas d'un compte, sans rien modifier sur le
// serveur. L'appel est bloquant.
pub fn receive_calendars(request sync_engine.CalendarRequest, mut access Access, mut errors []string) !domain.CalendarSnapshot {
	secret := access.secret(request.account)!
	return sync_engine.fetch_calendars(request, secret, mut errors)!
}

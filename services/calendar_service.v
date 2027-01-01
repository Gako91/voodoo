module services

import domain
import sync_engine

// receive_calendars reads an account's calendars, and its contacts if it is a
// Microsoft one, without changing anything on the server. The call is blocking.
pub fn receive_calendars(request sync_engine.CalendarRequest, mut access Access, mut errors []string) !domain.CalendarSnapshot {
	if request.account.uses_graph() {
		token := access.graph_token(request.account)!
		return sync_engine.fetch_outlook(request, token, mut errors) or {
			access.check(request.account, err)
			return err
		}
	}
	secret := access.secret(request.account)!
	return sync_engine.fetch_calendars(request, secret, mut errors)!
}

// receive_address_books reads an account's CardDAV address books. The call is blocking.
pub fn receive_address_books(request sync_engine.CalendarRequest, mut access Access, mut errors []string) !domain.BooksSnapshot {
	secret := access.secret(request.account)!
	return sync_engine.fetch_address_books(request, secret, mut errors)!
}

// save_online applies a change on the account's server. The call is blocking.
pub fn save_online(edit domain.OnlineEdit, mut access Access) !domain.OnlineResult {
	if !edit.account.uses_graph() {
		return sync_engine.save_caldav(edit, access.secret(edit.account)!)!
	}
	token := access.graph_token(edit.account)!
	return sync_engine.save_outlook(edit, token) or {
		access.check(edit.account, err)
		return err
	}
}

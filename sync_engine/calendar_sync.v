module sync_engine

import domain
import protocols.caldav
import time

// Période lue autour d'aujourd'hui.
const past_days = 366
const future_days = 731

// CalendarRequest décrit les agendas à lire pour un compte.
pub struct CalendarRequest {
pub:
	account domain.Account
	known   []domain.Calendar
}

// fetch_calendars lit les agendas d'un compte sans toucher à la base. Un agenda
// en échec n'empêche pas les autres : sa copie locale est gardée.
pub fn fetch_calendars(request CalendarRequest, secret string, mut errors []string) !domain.CalendarSnapshot {
	account := request.account
	client := if account.provider == .none {
		caldav.new_caldav_client(account.caldav_url, account.outgoing.username, secret)
	} else {
		caldav.new_token_client(account.caldav_url, secret)
	}
	now := time.now()
	today := now.ymmdd()
	calendars := client.fetch_calendars(account.id)!
	mut updates := []domain.CalendarUpdate{}
	for calendar in calendars {
		// La période avance : même inchangé, un agenda est relu chaque jour.
		if calendar.version != ''
			&& request.known.any(it.id == calendar.id && it.version == calendar.version && it.read_on == today) {
			continue
		}
		reading := client.fetch_events(calendar, now.add_days(-past_days), now.add_days(future_days)) or {
			errors << '${calendar.name} : ${err}'
			continue
		}
		updates << domain.CalendarUpdate{
			calendar: domain.Calendar{
				...calendar
				read_on: today
			}
			events:   reading.events
			skipped:  reading.skipped
		}
	}
	return domain.CalendarSnapshot{
		account_id: account.id
		source_url: account.caldav_url
		username:   account.outgoing.username
		calendars:  calendars
		updates:    updates
	}
}

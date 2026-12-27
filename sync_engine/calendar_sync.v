module sync_engine

import domain
import protocols.caldav
import time

// Période lue autour d'aujourd'hui.
const past_days = 366
const future_days = 731

// CalendarRequest décrit les agendas et les carnets à lire pour un compte.
pub struct CalendarRequest {
pub:
	account     domain.Account
	known       []domain.Calendar
	known_books []domain.AddressBook
}

// fetch_calendars lit les agendas d'un compte sans toucher à la base. Un agenda
// en échec n'empêche pas les autres : sa copie locale est gardée.
pub fn fetch_calendars(request CalendarRequest, secret string, mut errors []string) !domain.CalendarSnapshot {
	account := request.account
	client := caldav_client(account, secret)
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

fn caldav_client(account domain.Account, secret string) caldav.CalDavClient {
	return if account.provider == .none {
		caldav.new_caldav_client(account.caldav_url, account.outgoing.username, secret)
	} else {
		caldav.new_token_client(account.caldav_url, secret)
	}
}

// save_caldav applique une modification d'événement sur un serveur CalDAV.
pub fn save_caldav(edit domain.OnlineEdit, secret string) !domain.OnlineResult {
	client := caldav_client(edit.account, secret)
	match edit.action {
		.save_event {
			return domain.OnlineResult{
				event: client.save_event(edit.event_before, edit.event)!
			}
		}
		.delete_event {
			return domain.OnlineResult{
				event: client.delete_event(edit.event)!
			}
		}
		.save_contact, .delete_contact {
			return error('ce compte ne contient pas de contacts')
		}
	}
}

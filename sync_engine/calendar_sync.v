module sync_engine

import domain
import i18n
import protocols.caldav
import time

// Period read around today.
const past_days = 366
const future_days = 731

// CalendarRequest describes the calendars and address books to read for an account.
pub struct CalendarRequest {
pub:
	account     domain.Account
	known       []domain.Calendar
	known_books []domain.AddressBook
}

// fetch_calendars reads an account's calendars without touching the database. A
// calendar that fails does not stop the others: its local copy is kept.
pub fn fetch_calendars(request CalendarRequest, secret string, mut errors []string) !domain.CalendarSnapshot {
	account := request.account
	client := caldav_client(account, secret)
	now := time.now()
	today := now.ymmdd()
	calendars := client.fetch_calendars(account.id)!
	mut updates := []domain.CalendarUpdate{}
	for calendar in calendars {
		// The period moves on: even unchanged, a calendar is read again every day.
		if calendar.version != ''
			&& request.known.any(it.id == calendar.id && it.version == calendar.version && it.read_on == today) {
			continue
		}
		reading := client.fetch_events(calendar, now.add_days(-past_days), now.add_days(future_days)) or {
			errors << i18n.tr('{0}: {1}', calendar.name, err.str())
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

// save_caldav applies a change on a CalDAV or CardDAV server.
pub fn save_caldav(edit domain.OnlineEdit, secret string) !domain.OnlineResult {
	account := edit.account
	client := caldav_client(account, secret)
	books := caldav.new_carddav_client(account.carddav_url, account.outgoing.username, secret)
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
		.save_contact {
			return domain.OnlineResult{
				contact: books.save_contact(edit.contact_before, edit.contact)!
			}
		}
		.delete_contact {
			books.delete_contact(edit.contact)!
			return domain.OnlineResult{}
		}
	}
}

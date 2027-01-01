module sync_engine

import domain
import i18n
import protocols.graph
import time

// fetch_outlook reads the calendars and contacts of a Microsoft account.
pub fn fetch_outlook(request CalendarRequest, token string, mut errors []string) !domain.CalendarSnapshot {
	account := request.account
	client := graph.new_client(account.caldav_url, token)
	now := time.now()
	today := now.ymmdd()
	mut calendars := []domain.Calendar{}
	mut updates := []domain.CalendarUpdate{}
	for calendar in client.fetch_calendars(account.id)! {
		events := client.fetch_events(calendar, now.add_days(-past_days), now.add_days(future_days)) or {
			if err is graph.Unreadable {
				continue
			}
			errors << i18n.tr('{0}: {1}', calendar.name, err.str())
			calendars << calendar
			continue
		}
		read := domain.Calendar{
			...calendar
			version: graph.version(events)
			read_on: today
		}
		calendars << read
		if !request.known.any(it.id == read.id && it.version == read.version) {
			updates << domain.CalendarUpdate{
				calendar: read
				events:   events
			}
		}
	}
	mut contacts := ?[]domain.Contact(none)
	if found := client.fetch_contacts(account.id) {
		contacts = found
	} else {
		errors << i18n.tr('Contacts: {0}', err.str())
	}
	return domain.CalendarSnapshot{
		account_id: account.id
		source_url: account.caldav_url
		username:   account.outgoing.username
		calendars:  calendars
		updates:    updates
		contacts:   contacts
	}
}

// save_outlook applies a change in Outlook.
pub fn save_outlook(edit domain.OnlineEdit, token string) !domain.OnlineResult {
	client := graph.new_client(edit.account.caldav_url, token)
	match edit.action {
		.save_event {
			return domain.OnlineResult{
				event: client.save_event(edit.event_before, edit.event)!
			}
		}
		.save_contact {
			return domain.OnlineResult{
				contact: client.save_contact(edit.contact_before, edit.contact)!
			}
		}
		.delete_event {
			client.delete_event(edit.event)!
		}
		.delete_contact {
			client.delete_contact(edit.contact)!
		}
	}
	return domain.OnlineResult{}
}

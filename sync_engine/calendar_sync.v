module sync_engine

import domain
import storage
import protocols.caldav

pub struct CalendarSyncEngine {
pub mut:
	repo storage.CalendarRepository
}

pub fn new_calendar_sync_engine(repo storage.CalendarRepository) CalendarSyncEngine {
	return CalendarSyncEngine{
		repo: repo
	}
}

pub fn (mut e CalendarSyncEngine) sync_account(account domain.Account, password string) ! {
	mut client := caldav.new_caldav_client(account.incoming)
	calendars := client.fetch_calendars(password)!
	for cal in calendars {
		events := client.fetch_events(cal.caldav_url)!
		for event in events {
			e.repo.save_event(event)!
		}
	}
}

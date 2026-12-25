module caldav

import net.http
import domain

pub struct CalDavClient {
pub mut:
	config domain.ServerConfig
}

pub fn new_caldav_client(config domain.ServerConfig) CalDavClient {
	return CalDavClient{
		config: config
	}
}

pub fn (mut c CalDavClient) fetch_calendars(password string) ![]domain.Calendar {
	mut calendars := []domain.Calendar{}
	// Requete PROPFIND WebDAV / CalDAV
	req := http.Request{
		method: .propfind
		url:    'https://${c.config.host}:${c.config.port}/dav/calendars/'
	}
	_ := req.do() or {
		return calendars
	}
	return calendars
}

pub fn (mut c CalDavClient) fetch_events(calendar_url string) ![]domain.Event {
	mut events := []domain.Event{}
	return events
}

pub fn (mut c CalDavClient) create_event(calendar_url string, event domain.Event) ! {
	// Requete PUT avec format iCalendar (.ics)
}

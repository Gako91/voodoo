module caldav

import encoding.base64
import net.http
import net.urllib
import protocols.ical
import time
import domain
import i18n

const max_redirects = 5
const namespaces = 'xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav" xmlns:V="urn:ietf:params:xml:ns:carddav" xmlns:S="http://calendarserver.org/ns/" xmlns:A="http://apple.com/ns/ical/"'

// Service tells calendars from address books, which servers store the same way.
struct Service {
	path     string // agreed address on every server (RFC 6764)
	resource string // tag of an item
	home     string // property that gives the address of all items
	// Files: grouped request and its scope, content, format.
	multiget string
	depth    int
	data     string
	mime     string
	// Refusals from the server, translated when shown.
	not_found string // {0}: address
	no_such   string // {0}: address
	refused   string
	forbidden string
	gone      string
	changed   string
}

const calendar_service = Service{
	path:      '/.well-known/caldav'
	resource:  'calendar'
	home:      'C:calendar-home-set'
	multiget:  'C:calendar-multiget'
	depth:     1
	data:      'C:calendar-data'
	mime:      'text/calendar'
	not_found: i18n.mark('no calendar found at {0}')
	no_such:   i18n.mark('no calendar at this address: {0}')
	refused:   i18n.mark('calendar access denied, check the username and password')
	forbidden: i18n.mark('this calendar does not accept this change')
	gone:      i18n.mark('this event no longer exists on the server')
	changed:   i18n.mark('this event has just changed elsewhere. It is being reloaded: try again, only your changes will be added to it')
}
const contact_service = Service{
	path:      '/.well-known/carddav'
	resource:  'addressbook'
	home:      'V:addressbook-home-set'
	multiget:  'V:addressbook-multiget'
	data:      'V:address-data'
	mime:      'text/vcard'
	not_found: i18n.mark('no address book found at {0}')
	no_such:   i18n.mark('no address book at this address: {0}')
	refused:   i18n.mark('address book access denied, check the username and password')
	forbidden: i18n.mark('this address book does not accept this change')
	gone:      i18n.mark('this contact no longer exists on the server')
	changed:   i18n.mark('this contact has just changed elsewhere. It is being reloaded: try again, only your changes will be added to it')
}

// CalDavClient reads and edits calendars or address books.
pub struct CalDavClient {
	url      string
	username string
	password string
	token    string // OAuth2 token, instead of the password
	service  Service = calendar_service
}

pub fn new_caldav_client(url string, username string, password string) CalDavClient {
	return CalDavClient{
		url:      url
		username: username
		password: password
	}
}

pub fn new_token_client(url string, token string) CalDavClient {
	return CalDavClient{
		url:   url
		token: token
	}
}

fn (c CalDavClient) authorization() string {
	return if c.token != '' {
		'Bearer ${c.token}'
	} else {
		'Basic ' + base64.encode_str('${c.username}:${c.password}')
	}
}

// check_destination keeps the token for the provider's server: it also opens the
// mail.
fn (c CalDavClient) check_destination(url string) ! {
	domain.check_caldav_url(url)!
	if c.token != '' && urllib.parse(url)!.host != urllib.parse(c.url)!.host {
		return error(i18n.tr('calendar skipped: the server redirects to another address'))
	}
}

struct Answer {
	url       string // final address, after redirects
	resources []Resource
}

struct HttpError {
	Error
	status int
	text   string
}

fn (e HttpError) msg() string {
	return e.text
}

// fetch_calendars lists the user's calendars. The address entered may be that of
// the server, of the account or of a single calendar.
pub fn (c CalDavClient) fetch_calendars(account_id string) ![]domain.Calendar {
	home := c.find_home()!
	answer := c.query(.propfind, home, 1,
		'<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:displayname/><A:calendar-color/><S:getctag/><D:sync-token/><C:supported-calendar-component-set/><D:current-user-privilege-set/></D:prop></D:propfind>')!
	mut calendars := []domain.Calendar{}
	for resource in answer.resources {
		if descend(resource.props, 'resourcetype', 'calendar') == none
			|| !holds_events(resource) {
			continue
		}
		url := resolve(answer.url, resource.href)!
		name := text_at(resource.props, 'displayname')
		calendars << domain.Calendar{
			id:         '${account_id}|${url}'
			account_id: account_id
			name:       if name == '' { url.trim_right('/').all_after_last('/') } else { name }
			color:      clean_color(text_at(resource.props, 'calendar-color'))
			caldav_url: url
			version:    version_of(resource)
			can_edit:   can_write(resource)
		}
	}
	return calendars
}

// fetch_events reads the events of a calendar, with recurrences computed.
pub fn (c CalDavClient) fetch_events(calendar domain.Calendar, from time.Time, to time.Time) !ical.Reading {
	// One day of margin covers every time zone.
	start := from.add_days(-1).custom_format('YYYYMMDD')
	end := to.add_days(1).custom_format('YYYYMMDD')
	answer := c.query(.report, calendar.caldav_url, 1,
		'<C:calendar-query ${namespaces}><D:prop><D:getetag/><C:calendar-data/></D:prop><C:filter><C:comp-filter name="VCALENDAR"><C:comp-filter name="VEVENT"><C:time-range start="${start}T000000Z" end="${end}T000000Z"/></C:comp-filter></C:comp-filter></C:filter></C:calendar-query>')!
	mut reading := ical.Reading{}
	for resource in answer.resources {
		data := descend(resource.props, 'calendar-data') or { continue }
		part := ical.read_events(text(data), from, to)
		for event in part.events {
			reading.events << domain.Event{
				...event
				id:          '${calendar.id}|${event.id}'
				calendar_id: calendar.id
				href:        resource.href
				etag:        text_at(resource.props, 'getetag')
			}
		}
		reading.skipped << part.skipped
	}
	return reading
}

fn version_of(resource Resource) string {
	ctag := text_at(resource.props, 'getctag')
	return if ctag == '' { text_at(resource.props, 'sync-token') } else { ctag }
}

// can_write reads the privileges. A server that does not mention them will refuse
// by itself.
fn can_write(resource Resource) bool {
	set := descend(resource.props, 'current-user-privilege-set') or { return true }
	for privilege in children(set, 'privilege') {
		for name in ['all', 'write', 'write-content'] {
			if descend(privilege, name) != none {
				return true
			}
		}
	}
	return false
}

fn holds_events(resource Resource) bool {
	set := descend(resource.props, 'supported-calendar-component-set') or { return true }
	kinds := children(set, 'comp').map(it.attributes['name'].to_upper())
	return kinds.len == 0 || 'VEVENT' in kinds
}

// clean_color only keeps "#RRGGBB": the value ends up in the page.
fn clean_color(raw string) string {
	if raw.len < 7 || raw[0] != `#` || !raw[1..7].bytes().all(it.is_hex_digit()) {
		return ''
	}
	return raw[..7].to_lower()
}

// find_home finds the address that contains the calendars or the address books
// (RFC 4791, 6352 and 6764).
fn (c CalDavClient) find_home() !string {
	mut starts := [c.url]
	if urllib.parse(c.url)!.path in ['', '/'] {
		starts.prepend(resolve(c.url, c.service.path)!)
	}
	mut failure := IError(error(i18n.tr(c.service.not_found, c.url)))
	for start in starts {
		answer := c.find_properties(start) or {
			if err is HttpError {
				// Password refused: no point insisting, at the risk of being locked out.
				if err.status in [401, 403] {
					return err
				}
				failure = err
				continue
			}
			return err
		}
		if home := c.home_of(answer) {
			return home
		}
		principal := answer.resources[0] or { continue }
		href := text_at(principal.props, 'current-user-principal', 'href')
		if href != '' {
			if home := c.home_of(c.find_properties(resolve(answer.url, href)!)!) {
				return home
			}
		}
	}
	return failure
}

fn (c CalDavClient) find_properties(url string) !Answer {
	return c.query(.propfind, url, 0, '<D:propfind ${namespaces}><D:prop><D:resourcetype/><D:current-user-principal/><${c.service.home}/></D:prop></D:propfind>')!
}

fn (c CalDavClient) home_of(answer Answer) ?string {
	resource := answer.resources[0] or { return none }
	if descend(resource.props, 'resourcetype', c.service.resource) != none {
		return answer.url
	}
	href := text_at(resource.props, c.service.home.all_after(':'), 'href')
	if href == '' {
		return none
	}
	return resolve(answer.url, href) or { return none }
}

fn (c CalDavClient) query(method http.Method, address string, depth int, body string) !Answer {
	url, response := c.request(method, address, {
		'Content-Type': 'application/xml; charset=utf-8'
		'Depth':        depth.str()
	}, '<?xml version="1.0" encoding="utf-8"?>${body}')!
	match response.status_code {
		207 {
			return Answer{
				url:       url
				resources: parse_multistatus(response.body)!
			}
		}
		401, 403 {
			return c.refusal(response.status_code)
		}
		404, 405, 501 {
			return HttpError{
				status: response.status_code
				text:   i18n.tr(c.service.no_such, url)
			}
		}
		else {
			return unexpected(response.status_code)
		}
	}
}

fn (c CalDavClient) refusal(status int) IError {
	return HttpError{
		status: status
		text:   if c.token != '' {
			i18n.tr('calendar access denied: enable the CalDAV API in your Google project, or reconnect the account')
		} else {
			i18n.tr(c.service.refused)
		}
	}
}

fn unexpected(status int) IError {
	return HttpError{
		status: status
		text:   i18n.tr('the server replied {0}', status.str())
	}
}

// request follows redirects itself: the password must never go to an unencrypted
// address. It also returns the final address.
fn (c CalDavClient) request(method http.Method, address string, fields map[string]string, body string) !(string, http.Response) {
	mut url := address
	for _ in 0 .. max_redirects {
		c.check_destination(url)!
		mut header := http.new_header()
		header.add(.authorization, c.authorization())
		for name, value in fields {
			header.add_custom(name, value)!
		}
		request := http.Request{
			method:         method
			url:            url
			header:         header
			data:           body
			user_agent:     'Voodoo'
			allow_redirect: false
			max_retries:    1
		}
		response := request.do() or {
			return error(i18n.tr('server unreachable ({0}): {1}', urllib.parse(url)!.hostname(), err.msg()))
		}
		if response.status_code !in [301, 302, 303, 307, 308] {
			return url, response
		}
		url = resolve(url, response.header.get(.location) or { '' })!
	}
	return error(i18n.tr('too many redirects from {0}', address))
}

fn resolve(base string, reference string) !string {
	return urllib.parse(base)!.resolve_reference(urllib.parse(reference)!)!.str()
}

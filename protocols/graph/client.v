// Module graph: Outlook calendars and contacts, through Microsoft Graph.
module graph

import domain
import i18n
import json2
import net.http
import net.urllib
import protocols.wire
import time

// Beyond that, the server is probably returning the same page over and over.
const max_pages = 200

pub struct Client {
	base  string // the user's address, such as https://graph.microsoft.com/v1.0/me
	token string
}

pub fn new_client(base string, token string) Client {
	return Client{
		base:  base.trim_right('/')
		token: token
	}
}

struct HttpError {
	Error
	status int
	text   string
}

fn (e HttpError) msg() string {
	return e.text
}

struct Failure {
	error FailureDetail
}

struct FailureDetail {
	code    string
	message string
}

struct Page[T] {
	value []T
	next  string @[json: '@odata.nextLink']
}

// list reads a collection, page after page.
fn (c Client) list[T](path string) ![]T {
	mut items := []T{}
	mut url := c.base + path
	for _ in 0 .. max_pages {
		body := c.request(.get, url, '')!
		page := json2.decode[Page[T]](body) or {
			return error(i18n.tr('response from Outlook not understood'))
		}
		items << page.value
		if page.next == '' {
			return items
		}
		url = page.next
	}
	return error(i18n.tr('list from Outlook too long'))
}

// check_destination reserves the token for Microsoft Graph, even if a response
// gives another address.
fn (c Client) check_destination(url string) ! {
	domain.check_caldav_url(url)!
	base, target := urllib.parse(c.base)!, urllib.parse(url)!
	if target.host != base.host || target.scheme != base.scheme {
		return error(i18n.tr('response from Outlook refused: it points to another address'))
	}
}

// request only tries once: a repeated creation would make a duplicate.
fn (c Client) request(method http.Method, url string, body string) !string {
	c.check_destination(url)!
	mut header := http.new_header()
	header.add(.authorization, 'Bearer ${c.token}')
	header.add(.accept, 'application/json')
	if body != '' {
		header.add(.content_type, 'application/json')
	}
	// Plain text only, and dates in universal time.
	header.add_custom('Prefer', 'outlook.timezone="UTC", outlook.body-content-type="text"')!
	request := http.Request{
		method:         method
		url:            url
		header:         header
		data:           body
		user_agent:     'Voodoo'
		allow_redirect: false
		max_retries:    1
		read_timeout:   60 * time.second
	}
	response := request.do() or {
		return error(i18n.tr('Outlook is unreachable, check the Internet connection'))
	}
	if response.status_code in [200, 201, 204] {
		return response.body
	}
	failure := json2.decode[Failure](response.body) or { Failure{} }
	if response.status_code == 401 {
		return wire.TokenRefused{
			reason: failure.error.code
		}
	}
	return HttpError{
		status: response.status_code
		text:   match response.status_code {
			403 {
				i18n.tr('access refused by Outlook ({0}), reconnect the account in the settings',
					failure.error.code)
			}
			429, 503, 504 {
				i18n.tr('Outlook is busy, try again in a few minutes')
			}
			else {
				i18n.tr('Outlook answered {0}: {1}', response.status_code.str(), failure.error.message).trim_right(' :')
			}
		}
	}
}

// remove deletes an item; if it no longer exists, the job is done.
fn (c Client) remove(path string) ! {
	c.request(.delete, c.base + path, '') or {
		if err is HttpError && err.status in [404, 410] {
			return
		}
		return err
	}
}

fn segment(id string) string {
	return urllib.path_escape(domain.remote_id(id))
}

// line and text write values the way a form would return them: otherwise, an
// untouched field would look modified.
fn line(raw string) string {
	return text(raw).replace('\n', ' ').trim_space()
}

fn text(raw string) string {
	return raw.replace('\r\n', '\n').replace('\r', '\n')
}

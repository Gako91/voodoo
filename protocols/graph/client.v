// Module graph : agendas et contacts Outlook, par Microsoft Graph.
module graph

import domain
import json2
import net.http
import net.urllib
import protocols.wire
import time

// Au-delà, le serveur renvoie sans doute toujours la même page.
const max_pages = 200

pub struct Client {
	base  string // adresse de l'utilisateur, comme https://graph.microsoft.com/v1.0/me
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

// list lit une collection, page après page.
fn (c Client) list[T](path string) ![]T {
	mut items := []T{}
	mut url := c.base + path
	for _ in 0 .. max_pages {
		body := c.request(.get, url, '')!
		page := json2.decode[Page[T]](body) or { return error('réponse d’Outlook incomprise') }
		items << page.value
		if page.next == '' {
			return items
		}
		url = page.next
	}
	return error('liste d’Outlook trop longue')
}

// check_destination réserve le jeton à Microsoft Graph, même si une réponse
// donne une autre adresse.
fn (c Client) check_destination(url string) ! {
	domain.check_caldav_url(url)!
	base, target := urllib.parse(c.base)!, urllib.parse(url)!
	if target.host != base.host || target.scheme != base.scheme {
		return error('réponse d’Outlook refusée : elle renvoie vers une autre adresse')
	}
}

// request n'essaie qu'une fois : répétée, une création ferait un doublon.
fn (c Client) request(method http.Method, url string, body string) !string {
	c.check_destination(url)!
	mut header := http.new_header()
	header.add(.authorization, 'Bearer ${c.token}')
	header.add(.accept, 'application/json')
	if body != '' {
		header.add(.content_type, 'application/json')
	}
	// Texte seul, et dates en temps universel.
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
		return error('Outlook est injoignable, vérifiez la connexion à Internet')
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
				'accès refusé par Outlook (${failure.error.code}), reconnectez le compte dans les paramètres'
			}
			429, 503, 504 {
				'Outlook est occupé, réessayez dans quelques minutes'
			}
			else {
				'Outlook a répondu ${response.status_code} : ${failure.error.message}'.trim_right(' :')
			}
		}
	}
}

// remove supprime un élément ; s'il n'existe déjà plus, c'est fait.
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

// line et text écrivent les valeurs comme un formulaire les rendrait : sinon,
// un champ intact passerait pour modifié.
fn line(raw string) string {
	return text(raw).replace('\n', ' ').trim_space()
}

fn text(raw string) string {
	return raw.replace('\r\n', '\n').replace('\r', '\n')
}

module oauth

import encoding.base64
import i18n
import json2
import net.http
import net.urllib
import time

// Grant is the long-lived authorization of an account; it is kept in the keyring.
pub struct Grant {
pub:
	client_id     string
	client_secret string
	refresh_token string
}

pub fn (g Grant) encode() string {
	return json2.encode(g)
}

pub fn decode_grant(text string) !Grant {
	grant := json2.decode[Grant](text) or { Grant{} }
	if grant.refresh_token == '' {
		return Expired{}
	}
	return grant
}

// Expired: the authorization is no longer valid, the browser is needed again.
pub struct Expired {
	Error
}

pub fn (e Expired) msg() string {
	return i18n.tr('sign-in expired, reconnect the account in the settings')
}

// Token is an access token, valid for about an hour.
pub struct Token {
pub:
	access_token  string
	refresh_token string // empty: the old one remains valid
	expires_at    time.Time
}

// Session is the result of a sign-in in the browser.
pub struct Session {
pub:
	email           string
	username        string
	reads_calendars bool
	grant           Grant
	token           Token
	graph_token     Token
}

struct TokenAnswer {
	access_token      string
	refresh_token     string
	expires_in        int
	scope             string
	id_token          string
	error             string
	error_description string
}

struct Claims {
	email              string
	preferred_username string
}

// mail_scope specifies the wanted service when the provider has several.
fn (p Provider) mail_scope() string {
	return if p.graph_scopes.len > 0 { p.scopes.join(' ') } else { '' }
}

// renew gets a new access token for mail.
pub fn (p Provider) renew(grant Grant) !Token {
	return p.renew_for(grant, p.mail_scope())!
}

// renew_graph gets a new access token for calendars and contacts.
pub fn (p Provider) renew_graph(grant Grant) !Token {
	return p.renew_for(grant, p.graph_scopes.join(' '))!
}

// open_graph completes a sign-in. An organization may refuse calendars and
// contacts: mail then remains usable.
fn (p Provider) open_graph(session Session) Session {
	if p.graph_scopes.len == 0 {
		return session
	}
	token := p.renew_graph(session.grant) or { return session }
	return Session{
		...session
		reads_calendars: true
		graph_token:     token
		grant:           Grant{
			...session.grant
			refresh_token: if token.refresh_token == '' {
				session.grant.refresh_token
			} else {
				token.refresh_token
			}
		}
	}
}

fn (p Provider) renew_for(grant Grant, scope string) !Token {
	answer := p.request_token({
		'grant_type':    'refresh_token'
		'refresh_token': grant.refresh_token
		'client_id':     grant.client_id
		'client_secret': grant.client_secret
		'scope':         scope
	})!
	return answer.token()
}

fn (a TokenAnswer) token() Token {
	return Token{
		access_token:  a.access_token
		refresh_token: a.refresh_token
		expires_at:    time.now().add(a.expires_in * time.second)
	}
}

fn (p Provider) request_token(fields map[string]string) !TokenAnswer {
	mut form := []string{}
	for name, value in fields {
		if value != '' {
			form << '${name}=${urllib.query_escape(value)}'
		}
	}
	mut header := http.new_header()
	header.add(.content_type, 'application/x-www-form-urlencoded')
	header.add(.accept, 'application/json')
	request := http.Request{
		method:         .post
		url:            p.token_url
		header:         header
		data:           form.join('&')
		user_agent:     'Voodoo'
		allow_redirect: false
		max_retries:    1
	}
	response := request.do() or {
		return error(i18n.tr('{0} is unreachable, check the Internet connection', p.kind.label()))
	}
	answer := json2.decode[TokenAnswer](response.body) or {
		return error(i18n.tr('response from {0} not understood ({1})', p.kind.label(), response.status_code.str()))
	}
	if answer.error == 'invalid_grant' {
		return Expired{}
	}
	if answer.error != '' || response.status_code != 200 || answer.access_token == '' {
		detail := if answer.error_description != '' {
			answer.error_description.all_before('\r').all_before('\n')
		} else {
			answer.error
		}
		return error(i18n.tr('refused by {0} ({1}): {2}', p.kind.label(), response.status_code.str(), detail))
	}
	return answer
}

// session checks what the user granted, and for which address. The identity token
// comes straight from the provider: its signature would add nothing.
fn (p Provider) session(answer TokenAnswer, client_id string, client_secret string) !Session {
	if answer.refresh_token == '' {
		return error(i18n.tr('{0} did not give a long-lived authorization', p.kind.label()))
	}
	granted := answer.scope.fields()
	if p.kind == .google && gmail_scope !in granted {
		return error(i18n.tr('access to mail was not granted: try again and check all the boxes'))
	}
	claims := read_claims(answer.id_token)
	username := if p.kind == .microsoft && claims.preferred_username.contains('@') {
		claims.preferred_username
	} else {
		claims.email
	}
	email := if claims.email == '' { username } else { claims.email }
	if !email.contains('@') || (email + username).contains_any(' \r\n\0\x01') {
		return error(i18n.tr('{0} did not provide the address of the account', p.kind.label()))
	}
	return Session{
		email:           email
		username:        username
		reads_calendars: google_calendar_scope in granted
		grant:           Grant{
			client_id:     client_id
			client_secret: client_secret
			refresh_token: answer.refresh_token
		}
		token:           answer.token()
	}
}

fn read_claims(id_token string) Claims {
	parts := id_token.split('.')
	if parts.len != 3 {
		return Claims{}
	}
	return json2.decode[Claims](base64.url_decode_str(parts[1])) or { Claims{} }
}

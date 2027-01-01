module oauth

import i18n
import net
import net.urllib
import time
import vulpi.plugins.oauth as pkce

const answer_delay = 10 * time.minute
const max_request = 64 * 1024

// SignIn describes a sign-in to be done in the browser.
pub struct SignIn {
pub:
	client_id     string
	client_secret string
	login_hint    string // suggested address, to reconnect an account
	open          fn (url string) ! @[required]
	stopped       fn () bool        @[required]
}

// sign_in opens the browser and waits for the user to come back to an address on
// this computer. The call lasts until something is decided.
pub fn (p Provider) sign_in(request SignIn) !Session {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	defer {
		listener.close() or {}
	}
	redirect := '${p.redirect}:${listener.addr()!.port()!}'
	mut flow := pkce.new_flow(
		client_id:      request.client_id
		auth_endpoint:  p.auth_url
		token_endpoint: p.token_url
		redirect_uri:   redirect
		scopes:         [...p.scopes, ...p.graph_scopes]
	)!
	mut url := flow.start_authorization()!.url
	if request.login_hint != '' {
		url += '&login_hint=${urllib.query_escape(request.login_hint)}'
	}
	request.open(url)!
	answer := wait_for_answer(mut listener, flow.expected_state, request.stopped)!
	if reason := answer['error'] {
		if reason == 'access_denied' {
			return error(i18n.tr('sign-in refused in the browser'))
		}
		return error(i18n.tr('refused by {0}: {1}', p.kind.label(), answer['error_description'] or {
			reason
		}))
	}
	flow.handle_callback(answer)!
	session := p.session(p.request_token({
		'grant_type':    'authorization_code'
		'code':          flow.authorization_code
		'code_verifier': flow.code_verifier
		'redirect_uri':  redirect
		'client_id':     request.client_id
		'client_secret': request.client_secret
		'scope':         p.mail_scope()
	})!, request.client_id, request.client_secret)!
	return p.open_graph(session)
}

// wait_for_answer ignores any visit that does not carry the expected state:
// another program or another page may knock on this port.
fn wait_for_answer(mut listener net.TcpListener, state string, stopped fn () bool) !map[string]string {
	listener.set_accept_timeout(200 * time.millisecond)
	deadline := time.now().add(answer_delay)
	for time.now() < deadline {
		if stopped() {
			return error(i18n.tr('sign-in canceled'))
		}
		mut visitor := listener.accept() or { continue }
		answer := read_answer(mut visitor)
		is_expected := answer['state'] == state && ('code' in answer || 'error' in answer)
		reply(mut visitor, is_expected, 'error' in answer)
		visitor.close() or {}
		if is_expected {
			return answer
		}
	}
	return error(i18n.tr('no answer from the browser, try again'))
}

// read_answer reads the parameters of the requested address. A browser sometimes
// opens a connection in advance without sending anything: the wait is short.
fn read_answer(mut visitor net.TcpConn) map[string]string {
	visitor.set_read_timeout(time.second)
	visitor.set_write_timeout(time.second)
	mut received := []u8{}
	mut block := []u8{len: 4096}
	for received.len < max_request && !received.bytestr().contains('\r\n\r\n') {
		count := visitor.read(mut block) or { break }
		if count <= 0 {
			break
		}
		received << block[..count]
	}
	words := received.bytestr().all_before('\r\n').split(' ')
	if words.len != 3 || words[0] != 'GET' || !words[1].starts_with('/?') {
		return {}
	}
	mut answer := map[string]string{}
	for part in words[1][2..].split('&') {
		answer[part.all_before('=')] = urllib.query_unescape(part.all_after_first('=')) or {
			continue
		}
	}
	return answer
}

fn reply(mut visitor net.TcpConn, is_expected bool, is_refused bool) {
	status, text := if !is_expected {
		'404 Not Found', i18n.tr('Unknown page.')
	} else if is_refused {
		'200 OK', i18n.tr('The sign-in was not authorized. You can close this page and return to Voodoo.')
	} else {
		'200 OK', i18n.tr('All set. You can close this page and return to Voodoo.')
	}
	body := '<!doctype html><html lang="${i18n.code()}"><meta charset="utf-8"><title>Voodoo</title><body style="font:16px system-ui;margin:4em auto;max-width:32em"><p>${text}</p></body></html>'
	visitor.write_string('HTTP/1.1 ${status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ${body.len}\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n${body}') or {}
}

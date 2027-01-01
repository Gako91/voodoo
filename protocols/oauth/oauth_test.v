module oauth

import domain
import encoding.base64
import net
import net.http
import net.urllib
import time

// token_server replies with `answers` in order and records the bodies received.
fn token_server(status int, answers []string, requests chan string) !string {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	port := listener.addr()!.port()!
	spawn fn [status, answers, requests] (mut listener net.TcpListener) {
		for answer in answers {
			mut conn := listener.accept() or { return }
			mut text := ''
			mut block := []u8{len: 4096}
			for {
				count := conn.read(mut block) or { break }
				text += block[..count].bytestr()
				size := text.to_lower().all_after('content-length: ').int()
				if text.contains('\r\n\r\n') && text.all_after('\r\n\r\n').len >= size {
					break
				}
			}
			requests <- text.all_after('\r\n\r\n')
			conn.write_string('HTTP/1.1 ${status} X\r\nContent-Type: application/json\r\nContent-Length: ${answer.len}\r\nConnection: close\r\n\r\n${answer}') or {}
			conn.close() or {}
		}
	}(mut listener)
	return 'http://127.0.0.1:${port}/token'
}

fn identity(claims string) string {
	return 'e30.${base64.url_encode_str(claims)}.x'
}

fn parameters(url string) map[string]string {
	mut found := map[string]string{}
	for part in url.all_after('?').split('&') {
		found[part.all_before('=')] = urllib.query_unescape(part.all_after('=')) or { '' }
	}
	return found
}

fn google(token_url string) Provider {
	return Provider{
		...provider(.google) or { panic(err) }
		token_url: token_url
	}
}

const all_scopes = 'openid https://mail.google.com/ https://www.googleapis.com/auth/calendar'

fn test_sign_in() {
	requests := chan string{cap: 5}
	url := token_server(200, [
		'{"access_token":"access","refresh_token":"lasting","expires_in":3599,"scope":"${all_scopes}","id_token":"${identity('{"email":"me@gmail.com"}')}"}',
	], requests)!
	opened := chan string{cap: 1}
	visits := chan int{cap: 5}
	session := google(url).sign_in(
		client_id:     'voodoo'
		client_secret: 'secret & co'
		login_hint:    'me@gmail.com'
		open:          fn [opened, visits] (url string) ! {
			opened <- url
			spawn fn [url, visits] () {
				asked := parameters(url)
				home := asked['redirect_uri']
				// A silent connection and unrelated visits do not count.
				mut silent := net.dial_tcp(home.all_after('http://')) or { return }
				for path in ['/favicon.ico', '/?code=stolen&state=wrong',
					'/?code=c%2F1&state=${asked['state']}'] {
					response := http.get('${home}${path}') or { return }
					visits <- response.status_code
				}
				silent.close() or {}
			}()
		}
		stopped:       fn () bool {
			return false
		}
	)!
	assert session.email == 'me@gmail.com'
	assert session.username == 'me@gmail.com'
	assert session.reads_calendars
	assert session.grant == Grant{'voodoo', 'secret & co', 'lasting'}
	assert session.token.access_token == 'access'
	assert session.token.expires_at > time.now().add(50 * time.minute)
	answers := [<-visits, <-visits, <-visits]
	assert answers == [404, 404, 200]
	asked := parameters(<-opened)
	sent := parameters('?' + <-requests)
	assert asked['login_hint'] == 'me@gmail.com'
	assert asked['code_challenge_method'] == 'S256'
	assert sent['code'] == 'c/1'
	assert sent['client_secret'] == 'secret & co'
	assert sent['redirect_uri'] == asked['redirect_uri']
	assert sent['code_verifier'].len >= 43
	assert !asked.str().contains(sent['code_verifier']), 'the verifier stays secret'
}

fn failure_of(provider Provider, query string, stopped bool) string {
	provider.sign_in(
		client_id: 'voodoo'
		open:      fn [query] (url string) ! {
			spawn fn [url, query] () {
				asked := parameters(url)
				http.get('${asked['redirect_uri']}/?${query}&state=${asked['state']}') or {}
			}()
		}
		stopped:   fn [stopped] () bool {
			return stopped
		}
	) or { return err.msg() }
	return ''
}

fn test_refusals() {
	requests := chan string{cap: 5}
	assert failure_of(google('https://example.com'), 'error=access_denied', false) == 'sign-in refused in the browser'
	assert failure_of(google('https://example.com'), 'code=c', true) == 'sign-in canceled'
	partial := token_server(200, [
		'{"access_token":"a","refresh_token":"d","expires_in":3599,"scope":"openid"}',
	], requests)!
	assert failure_of(google(partial), 'code=c', false).contains('all the boxes')
	invalid := token_server(401, [
		'{"error":"invalid_client","error_description":"The OAuth client was not found."}',
	], requests)!
	assert failure_of(google(invalid), 'code=c', false) == 'refused by Google (401): The OAuth client was not found.'
}

fn test_expired_grant() {
	requests := chan string{cap: 5}
	url := token_server(400, ['{"error":"invalid_grant"}'], requests)!
	google(url).renew(Grant{'c', 's', 'r'}) or {
		assert err is Expired
		sent := parameters('?' + <-requests)
		assert sent['grant_type'] == 'refresh_token'
		return
	}
	assert false
}

fn test_microsoft_account() {
	microsoft := provider(.microsoft)!
	session := microsoft.session(TokenAnswer{
		access_token:  'a'
		refresh_token: 'r'
		id_token:      identity('{"email":"first.last@school.example","preferred_username":"flast@school.example"}')
	}, 'c', '')!
	account := configure(domain.Account{
		id:   'acc'
		name: 'School'
	}, .microsoft, session)
	assert account.id == 'acc'
	assert account.name == 'School'
	assert account.email_address == 'first.last@school.example'
	assert account.incoming.username == 'flast@school.example'
	assert account.incoming.uses_token && account.outgoing.uses_token
	assert account.caldav_url == ''
	open := configure(domain.Account{}, .microsoft, Session{ ...session, reads_calendars: true })
	assert open.caldav_url == graph_url && open.uses_graph()
	assert decode_grant(session.grant.encode())! == session.grant
	if _ := decode_grant('old password') {
		assert false
	}
}

fn test_microsoft_needs_one_token_per_service() {
	requests := chan string{cap: 5}
	identified := '{"access_token":"mail","refresh_token":"d1","expires_in":3599,"id_token":"${identity('{"email":"me@outlook.com"}')}"}'
	url := token_server(200, [identified,
		'{"access_token":"calendar","refresh_token":"d2","expires_in":3599}'], requests)!
	microsoft := Provider{
		...provider(.microsoft)!
		token_url: url
	}
	opened := chan string{cap: 1}
	session := microsoft.sign_in(
		client_id: 'voodoo'
		open:      fn [opened] (url string) ! {
			opened <- url
			spawn fn [url] () {
				asked := parameters(url)
				http.get('${asked['redirect_uri']}/?code=c&state=${asked['state']}') or {}
			}()
		}
		stopped:   fn () bool {
			return false
		}
	)!
	asked := parameters(<-opened)['scope']
	assert asked.contains('IMAP.AccessAsUser.All') && asked.contains('Contacts.ReadWrite')
	mail := parameters('?' + <-requests)['scope']
	graph := parameters('?' + <-requests)
	assert mail.contains('IMAP') && !mail.contains('graph.microsoft.com')
	assert graph['scope'].contains('Calendars.ReadWrite') && !graph['scope'].contains('outlook.office.com')
	assert graph['refresh_token'] == 'd1'
	assert session.token.access_token == 'mail'
	assert session.graph_token.access_token == 'calendar'
	assert session.grant.refresh_token == 'd2'
	assert session.reads_calendars
}

fn test_refused_calendars_leave_the_mail_working() {
	requests := chan string{cap: 5}
	url := token_server(400, ['{"error":"consent_required","error_description":"no"}'], requests)!
	microsoft := Provider{
		...provider(.microsoft)!
		token_url: url
	}
	session := microsoft.open_graph(Session{ email: 'a@b.fr', grant: Grant{'c', '', 'd1'} })
	assert !session.reads_calendars
	assert session.grant.refresh_token == 'd1'
}

module services

import domain
import net
import protocols.oauth
import protocols.wire
import time

@[heap]
struct Vault {
mut:
	secrets map[string]string
}

fn (v &Vault) set(key string, secret string) ! {
	mut vault := unsafe { v }
	vault.secrets[key] = secret
}

fn (v &Vault) get(key string) !string {
	return v.secrets[key] or { error('missing') }
}

fn (v &Vault) delete(key string) ! {
	mut vault := unsafe { v }
	vault.secrets.delete(key)
}

// renewals gives a numbered token on each request, and a new refresh token.
fn renewals(mut listener net.TcpListener, asked chan bool) {
	for n := 1; true; n++ {
		mut conn := listener.accept() or { return }
		mut block := []u8{len: 8192}
		conn.read(mut block) or {}
		asked <- true
		time.sleep(50 * time.millisecond)
		body := '{"access_token":"access${n}","refresh_token":"refresh${n}","expires_in":3600}'
		conn.write_string('HTTP/1.1 200 OK\r\nContent-Length: ${body.len}\r\nConnection: close\r\n\r\n${body}') or {}
		conn.close() or {}
	}
}

fn test_token_is_renewed_once_and_kept() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	url := 'http://127.0.0.1:${listener.addr()!.port()!}/'
	asked := chan bool{cap: 10}
	spawn renewals(mut listener, asked)
	vault := &Vault{
		secrets: {
			'smtp-acc': oauth.Grant{'client', 'secret', 'refresh0'}.encode()
			'smtp-pwd': 'password'
		}
	}
	mut access := &Access{
		credentials: vault
		provider_of: fn [url] (kind domain.OAuthProvider) !oauth.Provider {
			return oauth.Provider{
				kind:      kind
				token_url: url
			}
		}
	}
	account := domain.Account{
		id:       'acc'
		provider: .google
	}
	assert access.secret(domain.Account{ id: 'pwd' })! == 'password'

	mut tasks := []thread !string{}
	for _ in 0 .. 4 {
		tasks << spawn access.secret(account)
	}
	for task in tasks {
		token := task.wait()!
		assert token == 'access1'
	}
	assert asked.len == 1, 'a single request for four tasks'
	assert oauth.decode_grant(vault.secrets['smtp-acc'])!.refresh_token == 'refresh1'

	// A failure keeps the token, a refusal by the server asks for a new one.
	access.check(account, error('connection interrupted'))
	assert access.secret(account)! == 'access1'
	access.check(account, wire.TokenRefused{})
	assert access.secret(account)! == 'access2'

	// A token about to expire is no longer used.
	access.keep('acc', oauth.Token{
		access_token: 'old'
		expires_at:   time.now().add(time.minute)
	})
	assert access.secret(account)! == 'access3'
}

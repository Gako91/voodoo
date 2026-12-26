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
	return v.secrets[key] or { error('absent') }
}

fn (v &Vault) delete(key string) ! {
	mut vault := unsafe { v }
	vault.secrets.delete(key)
}

// renewals donne un jeton numéroté à chaque demande, et un nouveau jeton durable.
fn renewals(mut listener net.TcpListener, asked chan bool) {
	for n := 1; true; n++ {
		mut conn := listener.accept() or { return }
		mut block := []u8{len: 8192}
		conn.read(mut block) or {}
		asked <- true
		time.sleep(50 * time.millisecond)
		body := '{"access_token":"acces${n}","refresh_token":"durable${n}","expires_in":3600}'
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
			'smtp-acc': oauth.Grant{'client', 'secret', 'durable0'}.encode()
			'smtp-mdp': 'mot de passe'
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
	assert access.secret(domain.Account{ id: 'mdp' })! == 'mot de passe'

	mut tasks := []thread !string{}
	for _ in 0 .. 4 {
		tasks << spawn access.secret(account)
	}
	for task in tasks {
		token := task.wait()!
		assert token == 'acces1'
	}
	assert asked.len == 1, 'une seule demande pour quatre tâches'
	assert oauth.decode_grant(vault.secrets['smtp-acc'])!.refresh_token == 'durable1'

	// Une panne garde le jeton, un refus du serveur en demande un neuf.
	access.check(account, error('connexion interrompue'))
	assert access.secret(account)! == 'acces1'
	access.check(account, wire.TokenRefused{})
	assert access.secret(account)! == 'acces2'

	// Un jeton presque fini n'est plus utilisé.
	access.keep('acc', oauth.Token{
		access_token: 'vieux'
		expires_at:   time.now().add(time.minute)
	})
	assert access.secret(account)! == 'acces3'
}

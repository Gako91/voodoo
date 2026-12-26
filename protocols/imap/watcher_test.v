module imap

import domain
import net
import protocols.wire
import time

fn watch_server(mut listener net.TcpListener, script fn (mut net.TcpConn)) {
	mut conn := listener.accept() or { return }
	conn.set_read_timeout(5 * time.second)
	script(mut conn)
	conn.close() or {}
}

// answer attend une commande et y répond ; `extra` précède la fin de commande.
fn answer(mut conn net.TcpConn, command string, extra string) {
	line := conn.read_line().trim_space()
	assert line.all_after(' ') == command
	conn.write_string('${extra}${line.all_before(' ')} OK fini\r\n') or {}
}

fn start_watcher(script fn (mut net.TcpConn)) !Watcher {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	listener.set_accept_timeout(5 * time.second)
	port := int(listener.addr()!.port()!)
	spawn watch_server(mut listener, script)
	mut w := new_watcher(domain.ServerConfig{ host: '127.0.0.1', port: port })
	w.poll = 30 * time.millisecond
	return w
}

fn never() bool {
	return false
}

fn test_only_new_messages_are_reported() {
	mut w := start_watcher(fn (mut conn net.TcpConn) {
		conn.write_string('* OK pret\r\n') or {}
		answer(mut conn, 'CAPABILITY', '* CAPABILITY IMAP4rev1 IDLE\r\n')
		answer(mut conn, 'EXAMINE INBOX', '* 3 EXISTS\r\n* OK [UIDVALIDITY 7] ok\r\n')
		idle := conn.read_line().trim_space()
		assert idle.ends_with(' IDLE')
		conn.write_string('+ attente\r\n* 2 FETCH (FLAGS (\\Seen))\r\n* OK toujours la\r\n* 1 EXPUNGE\r\n* 2 EXISTS\r\n') or {}
		time.sleep(100 * time.millisecond)
		conn.write_string('* 3 EX') or {}
		time.sleep(60 * time.millisecond)
		conn.write_string('ISTS\r\n') or {}
		assert conn.read_line().trim_space() == 'DONE'
		conn.write_string('* 4 EXISTS\r\n${idle.all_before(' ')} OK fini\r\n') or {}
		assert conn.read_line().trim_space().ends_with(' IDLE')
		conn.write_string('+ attente\r\n* BYE\r\n') or {}
	})!
	w.open('')!
	assert w.messages == 3
	mut arrived := w.wait(never)!
	assert arrived
	assert w.messages == 3
	// Le renouvellement de l'attente ne perd pas le message annoncé pendant ce temps.
	w.idle_end = time.now()
	arrived = w.wait(never)!
	assert arrived
	assert w.messages == 4
	if _ := w.wait(never) {
		assert false, 'connexion fermée'
	}
	arrived = w.wait(fn () bool {
		return true
	})!
	assert !arrived
	w.close()
}

fn test_server_without_idle_is_recognized() {
	mut w := start_watcher(fn (mut conn net.TcpConn) {
		conn.write_string('* OK pret\r\n') or {}
		answer(mut conn, 'CAPABILITY', '* CAPABILITY IMAP4rev1\r\n')
	})!
	w.open('') or {
		assert err is IdleUnsupported
		w.close()
		return
	}
	assert false
}

fn test_watcher_keeps_the_password_off_clear_connections() {
	mut w := new_watcher(domain.ServerConfig{ host: '127.0.0.1', port: 1, username: 'moi' })
	w.open('secret') or {
		assert err.msg().contains('chiffrée')
		return
	}
	assert false
}

fn test_token_log_in() {
	for is_accepted in [true, false] {
		mut w := start_watcher(fn [is_accepted] (mut conn net.TcpConn) {
			line := conn.read_line().trim_space()
			tag := line.all_before(' ')
			if is_accepted {
				conn.write_string('* CAPABILITY IDLE\r\n${tag} OK bienvenue\r\n') or {}
				return
			}
			conn.write_string('+ eyJzdGF0dXMiOiI0MDAifQ==\r\n') or {}
			assert conn.read_line() == '\r\n'
			conn.write_string('${tag} NO refus\r\n') or {}
		})!
		w.conn = wire.open(w.config, network_timeout)!
		mut failure := IError(none)
		w.log_in_with_token('jeton') or { failure = err }
		assert failure is wire.TokenRefused == !is_accepted
		w.close()
	}
}

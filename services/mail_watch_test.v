module services

import domain
import net
import time

struct EmptyPassword {}

fn (c EmptyPassword) set(_ string, _ string) ! {}

fn (c EmptyPassword) get(_ string) !string {
	return ''
}

fn (c EmptyPassword) delete(_ string) ! {}

// serve_idle announces one message per read of `arrivals`, on one connection.
fn serve_idle(mut listener net.TcpListener, capabilities string, connected chan bool, arrivals chan bool) {
	for {
		mut conn := listener.accept() or { return }
		connected <- true
		conn.write_string('* OK ready\r\n') or {}
		for {
			line := conn.read_line().trim_space()
			if line == '' {
				break
			}
			tag := line.all_before(' ')
			if line.ends_with('CAPABILITY') {
				conn.write_string('* CAPABILITY ${capabilities}\r\n') or {}
			} else if line.ends_with('IDLE') {
				conn.write_string('+ idling\r\n') or {}
				_ := <-arrivals or { break }
				conn.write_string('* 1 EXISTS\r\n') or {}
				continue
			}
			conn.write_string('${tag} OK done\r\n') or {}
		}
		conn.close() or {}
	}
}

fn received(ch chan bool, within time.Duration) bool {
	select {
		_ := <-ch {
			return true
		}
		within {
			return false
		}
	}
	return false
}

fn watch_case(capabilities string) !(&MailWatch, domain.Account, chan bool, chan bool, chan bool) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	connected := chan bool{cap: 10}
	arrivals := chan bool{cap: 10}
	changes := chan bool{cap: 10}
	account := domain.Account{
		id:       'acc'
		incoming: domain.ServerConfig{
			host: '127.0.0.1'
			port: int(listener.addr()!.port()!)
		}
	}
	spawn serve_idle(mut listener, capabilities, connected, arrivals)
	watch := new_mail_watch(new_access(EmptyPassword{}), fn [changes] () {
		changes <- true
	})
	return watch, account, connected, arrivals, changes
}

fn test_watch_reports_arrivals_with_one_connection() {
	mut watch, account, connected, arrivals, changes := watch_case('IDLE')!
	watch.follow(account)
	watch.follow(account)
	assert received(connected, 3 * time.second)
	assert received(changes, 3 * time.second), 'a message may have arrived before the connection'
	assert !received(changes, 100 * time.millisecond)
	arrivals <- true
	assert received(changes, 3 * time.second)
	watch.follow(account)
	assert !received(connected, 200 * time.millisecond), 'a single connection per account'
	watch.reset()
	watch.follow(account)
	assert !watch.is_current(0)
	assert watch.states['acc'].is_active, 'a modified account is watched again'
}

fn test_failures_are_not_retried_at_once() {
	mut watch, account, connected, _, changes := watch_case('IMAP4rev1')!
	watch.follow(account)
	assert received(connected, 3 * time.second)
	for _ in 0 .. 100 {
		if !watch.states['acc'].is_active {
			break
		}
		time.sleep(20 * time.millisecond)
	}
	assert watch.states['acc'].is_useless
	watch.follow(account)
	assert !received(connected, 100 * time.millisecond)
	assert !received(changes, 10 * time.millisecond)

	other := domain.Account{
		id:       'unreachable'
		incoming: domain.ServerConfig{
			host: '127.0.0.1'
			port: 1
		}
	}
	watch.follow(other)
	for _ in 0 .. 100 {
		if !watch.states['unreachable'].is_active {
			break
		}
		time.sleep(20 * time.millisecond)
	}
	state := watch.states['unreachable']
	assert !state.is_active && !state.is_useless
	assert state.retry_at > time.now().add(3 * time.minute)
}

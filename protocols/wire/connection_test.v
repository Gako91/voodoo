module wire

import domain
import net
import time

fn listen() !(&net.TcpListener, domain.ServerConfig) {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0')!
	listener.set_accept_timeout(5 * time.second)
	return listener, domain.ServerConfig{
		host: '127.0.0.1'
		port: int(listener.addr()!.port()!)
	}
}

fn test_lines_survive_fragments_and_timeouts() {
	mut listener, config := listen()!
	mut c := open(config, 100 * time.millisecond)!
	mut peer := listener.accept()!
	peer.write_string('un\r\ndeux\n\r\ntro')!
	assert c.read_line()! == 'un'
	assert c.read_line()! == 'deux'
	assert c.read_line()! == ''
	if _ := c.read_line() {
		assert false
	} else {
		assert is_timeout(err)
	}
	peer.write_string('is\r\n')!
	assert c.read_line()! == 'trois', 'le début reçu avant le délai est gardé'

	c.write_line('bonjour')!
	assert peer.read_line() == 'bonjour\r\n'
	if _ := c.write_line('a\r\nb') {
		assert false
	}
	peer.write_string('x'.repeat(max_line + 10_000))!
	if _ := c.read_line() {
		assert false
	} else {
		assert err.msg().contains('trop longue')
	}
	peer.close()!
	c.close()
	c.close()
	listener.close()!
}

fn test_text_before_encryption_is_refused() {
	mut listener, config := listen()!
	mut c := open(config, time.second)!
	mut peer := listener.accept()!
	peer.write_string('220 prêt\r\n250 ajouté par un tiers\r\n')!
	c.read_line()!
	c.start_tls() or { assert err.msg().contains('avant le chiffrement') }
	assert !c.is_secure()
	peer.close()!
	if _ := c.read_line() {
		assert true
	}
	if _ := c.read_line() {
		assert false
	} else {
		assert !is_timeout(err)
	}
	c.close()
	listener.close()!
}

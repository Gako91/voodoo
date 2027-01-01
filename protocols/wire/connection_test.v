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
	peer.write_string('one\r\ntwo\n\r\nthr')!
	assert c.read_line()! == 'one'
	assert c.read_line()! == 'two'
	assert c.read_line()! == ''
	if _ := c.read_line() {
		assert false
	} else {
		assert is_timeout(err)
	}
	peer.write_string('ee\r\n')!
	assert c.read_line()! == 'three', 'the beginning received before the timeout is kept'

	c.write_line('hello')!
	assert peer.read_line() == 'hello\r\n'
	if _ := c.write_line('a\r\nb') {
		assert false
	}
	peer.write_string('x'.repeat(max_line + 10_000))!
	if _ := c.read_line() {
		assert false
	} else {
		assert err.msg().contains('too long')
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
	peer.write_string('220 ready\r\n250 added by a third party\r\n')!
	c.read_line()!
	c.start_tls() or { assert err.msg().contains('before encryption') }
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

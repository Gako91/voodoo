// Module wire: a line-based connection, encrypted or not, shared by the protocols
// that V's library does not fully cover.
module wire

import domain
import i18n
import net
import net.ssl
import protocols.tls
import time

// A longer response does not come from a mail server.
const max_line = 64 * 1024
// The write timeout applies to one block: a large message may be slow.
const block_bytes = 16 * 1024

@[heap]
pub struct Connection {
	host string
mut:
	tcp     &net.TcpConn
	secure  &ssl.SSLConn = unsafe { nil }
	pending []u8 // received, not read yet
	closed  bool
}

// open connects to the server; only STARTTLS is left for the caller to negotiate.
pub fn open(config domain.ServerConfig, timeout time.Duration) !&Connection {
	mut c := &Connection{
		host: config.host
		tcp:  net.dial_tcp('${config.host}:${config.port}') or {
			return error(i18n.tr('server unreachable ({0}:{1})', config.host, config.port.str()))
		}
	}
	c.set_timeout(timeout)
	if config.security == .ssl_tls {
		c.start_tls() or {
			c.close()
			return err
		}
	}
	return c
}

// start_tls encrypts the connection and checks the server's certificate.
pub fn (mut c Connection) start_tls() ! {
	// Text received before encryption may have been added by a third party.
	if c.pending.len > 0 {
		return error(i18n.tr('unexpected response before encryption'))
	}
	mut secure := ssl.new_ssl_conn(
		validate:               true
		verify:                 tls.system_ca_bundle()!
		in_memory_verification: true
	)!
	secure.connect(mut c.tcp, c.host) or {
		return error(if err.msg().contains('certificate') {
			i18n.tr('the certificate of server {0} is not valid', c.host)
		} else {
			i18n.tr('encryption failed, check the port and the security type')
		})
	}
	c.secure = secure
}

pub fn (c &Connection) is_secure() bool {
	return c.secure != unsafe { nil }
}

pub fn (mut c Connection) set_timeout(timeout time.Duration) {
	c.tcp.set_read_timeout(timeout)
	c.tcp.set_write_timeout(timeout)
	if c.is_secure() {
		c.secure.set_read_timeout(timeout)
		c.secure.set_write_timeout(timeout)
	}
}

// read_line returns the next line, without its ending. After a timeout, what
// was already received stays available for the next read.
pub fn (mut c Connection) read_line() !string {
	mut searched := 0
	for {
		end := index_from(c.pending, `\n`, searched)
		if end >= 0 {
			line := c.pending[..end].bytestr().trim_right('\r')
			c.pending = c.pending[end + 1..].clone()
			return line
		}
		searched = c.pending.len
		if searched > max_line {
			return error(i18n.tr('server response too long'))
		}
		mut block := []u8{len: 4096}
		received := c.receive(mut block) or {
			if is_timeout(err) {
				return error_with_code(i18n.tr('the server is not responding'), net.err_timed_out_code)
			}
			return error(i18n.tr('connection interrupted'))
		}
		if received <= 0 {
			return error(i18n.tr('connection closed by the server'))
		}
		c.pending << block[..received]
	}
	return error('')
}

fn (mut c Connection) receive(mut block []u8) !int {
	return if c.is_secure() { c.secure.read(mut block)! } else { c.tcp.read(mut block)! }
}

// is_timeout tells a silent server from a lost connection.
pub fn is_timeout(err IError) bool {
	return err.code() == net.err_timed_out_code
}

fn index_from(bytes []u8, wanted u8, start int) int {
	for i in start .. bytes.len {
		if bytes[i] == wanted {
			return i
		}
	}
	return -1
}

pub fn (mut c Connection) write(bytes []u8) ! {
	for start := 0; start < bytes.len; start += block_bytes {
		block := bytes[start..int_min(start + block_bytes, bytes.len)]
		if c.is_secure() {
			c.secure.write(block)!
		} else {
			c.tcp.write(block)!
		}
	}
}

// write_line refuses a text that would contain a second command.
pub fn (mut c Connection) write_line(line string) ! {
	if line.contains_any('\r\n\0') {
		return error(i18n.tr('invalid command'))
	}
	c.write('${line}\r\n'.bytes())!
}

pub fn (mut c Connection) close() {
	if c.closed {
		return
	}
	c.closed = true
	if c.is_secure() {
		c.secure.shutdown() or {}
	}
	c.tcp.close() or {}
}

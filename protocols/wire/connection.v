// Module wire : connexion par lignes, chiffrée ou non, commune aux protocoles
// que la bibliothèque de V ne couvre pas entièrement.
module wire

import domain
import net
import net.ssl
import protocols.tls
import time

// Une réponse plus longue ne vient pas d'un serveur de courrier.
const max_line = 64 * 1024
// Le délai d'écriture vaut pour un bloc : un gros message peut être lent.
const block_bytes = 16 * 1024

@[heap]
pub struct Connection {
	host string
mut:
	tcp     &net.TcpConn
	secure  &ssl.SSLConn = unsafe { nil }
	pending []u8 // reçu, pas encore lu
	closed  bool
}

// open se connecte au serveur ; seul STARTTLS reste à négocier par l'appelant.
pub fn open(config domain.ServerConfig, timeout time.Duration) !&Connection {
	mut c := &Connection{
		host: config.host
		tcp:  net.dial_tcp('${config.host}:${config.port}') or {
			return error('serveur injoignable (${config.host}:${config.port})')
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

// start_tls chiffre la connexion et vérifie le certificat du serveur.
pub fn (mut c Connection) start_tls() ! {
	// Du texte reçu avant le chiffrement a pu être ajouté par un tiers.
	if c.pending.len > 0 {
		return error('réponse inattendue avant le chiffrement')
	}
	mut secure := ssl.new_ssl_conn(
		validate:               true
		verify:                 tls.system_ca_bundle()!
		in_memory_verification: true
	)!
	secure.connect(mut c.tcp, c.host) or {
		return error(if err.msg().contains('certificate') {
			'le certificat du serveur ${c.host} n’est pas valable'
		} else {
			'chiffrement impossible, vérifiez le port et le type de sécurité'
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

// read_line renvoie la ligne suivante, sans sa fin. Après un délai dépassé, ce
// qui était déjà reçu reste disponible pour la lecture suivante.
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
			return error('réponse du serveur trop longue')
		}
		mut block := []u8{len: 4096}
		received := c.receive(mut block) or {
			if is_timeout(err) {
				return error_with_code('le serveur ne répond pas', net.err_timed_out_code)
			}
			return error('connexion interrompue')
		}
		if received <= 0 {
			return error('connexion fermée par le serveur')
		}
		c.pending << block[..received]
	}
	return error('')
}

fn (mut c Connection) receive(mut block []u8) !int {
	return if c.is_secure() { c.secure.read(mut block)! } else { c.tcp.read(mut block)! }
}

// is_timeout distingue un serveur silencieux d'une connexion perdue.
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

// write_line refuse un texte qui contiendrait une seconde commande.
pub fn (mut c Connection) write_line(line string) ! {
	if line.contains_any('\r\n\0') {
		return error('commande invalide')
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

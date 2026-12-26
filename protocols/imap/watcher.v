module imap

import domain
import protocols.wire
import time

// Les serveurs coupent après 30 minutes d'attente, certains routeurs bien avant.
const idle_renewal = 9 * time.minute
const idle_poll = 10 * time.second

// IdleUnsupported : ce serveur ne sait pas prévenir de l'arrivée d'un message.
pub struct IdleUnsupported {
	Error
}

pub fn (e IdleUnsupported) msg() string {
	return 'ce serveur ne signale pas les nouveaux messages'
}

// Watcher attend les nouveaux messages de la réception (IDLE, RFC 2177), que
// net.imap ne propose pas. Il ouvre la boîte sans pouvoir la modifier.
pub struct Watcher {
	config domain.ServerConfig
mut:
	conn     &wire.Connection = unsafe { nil }
	tags     int
	messages int       // nombre annoncé par le serveur
	idle_tag string    // commande IDLE en cours, ou vide
	idle_end time.Time // moment de la renouveler
	poll     time.Duration = idle_poll
}

pub fn new_watcher(config domain.ServerConfig) Watcher {
	return Watcher{
		config: config
	}
}

pub fn (mut w Watcher) open(secret string) ! {
	if w.config.username != '' && w.config.security == .none {
		return error('identifiants non envoyés : la connexion à ce serveur n’est pas chiffrée')
	}
	w.conn = wire.open(w.config, network_timeout)!
	greeting := w.conn.read_line()!
	if !greeting.to_upper().starts_with('* OK') {
		return error('connexion refusée par le serveur')
	}
	if w.config.security == .starttls {
		w.command('STARTTLS')!
		w.conn.start_tls()!
	}
	if w.config.uses_token {
		w.log_in_with_token(secret)!
	} else if w.config.username != '' {
		w.log_in(secret)!
	}
	mut capabilities := []string{}
	for line in w.command('CAPABILITY')! {
		if line.to_upper().starts_with('* CAPABILITY') {
			capabilities << line.to_upper().fields()
		}
	}
	if 'IDLE' !in capabilities {
		return IdleUnsupported{}
	}
	w.command('EXAMINE INBOX')!
}

pub fn (mut w Watcher) close() {
	if w.conn != unsafe { nil } {
		w.conn.close()
	}
}

// log_in transmet les identifiants en « littéraux », qui acceptent tout caractère.
fn (mut w Watcher) log_in(password string) ! {
	tag := w.next_tag()
	w.conn.write_line('${tag} LOGIN {${w.config.username.len}}')!
	w.continuation(tag)!
	w.conn.write('${w.config.username} {${password.len}}\r\n'.bytes())!
	w.continuation(tag)!
	w.conn.write('${password}\r\n'.bytes())!
	w.finish(tag)!
}

fn (mut w Watcher) log_in_with_token(token string) ! {
	tag := w.next_tag()
	w.conn.write_line('${tag} AUTHENTICATE XOAUTH2 ${wire.xoauth2(w.config.username, token)}')!
	for {
		line := w.conn.read_line()!
		if line.starts_with('+') {
			// Le motif du refus ; une ligne vide en demande la confirmation.
			w.conn.write_line('')!
		} else if line.starts_with('${tag} ') {
			if line[tag.len + 1..].to_upper().starts_with('OK') {
				return
			}
			return wire.TokenRefused{}
		}
	}
}

fn (mut w Watcher) next_tag() string {
	w.tags++
	return 'v${w.tags}'
}

fn (mut w Watcher) command(text string) ![]string {
	tag := w.next_tag()
	w.conn.write_line('${tag} ${text}')!
	return w.finish(tag)!
}

// finish lit jusqu'à la fin de la commande et renvoie les lignes précédentes.
fn (mut w Watcher) finish(tag string) ![]string {
	mut lines := []string{}
	for {
		line := w.conn.read_line()!
		if line.starts_with('${tag} ') {
			if !line[tag.len + 1..].to_upper().starts_with('OK') {
				return error('refusé par le serveur : ${line[tag.len + 1..]}')
			}
			return lines
		}
		w.notice(line)!
		lines << line
	}
	return lines
}

// continuation attend le feu vert « + » du serveur.
fn (mut w Watcher) continuation(tag string) ! {
	for {
		line := w.conn.read_line()!
		if line.starts_with('+') {
			return
		}
		if line.starts_with('${tag} ') {
			return error('refusé par le serveur : ${line[tag.len + 1..]}')
		}
		w.notice(line)!
	}
}

// notice tient le compte des messages, et indique s'il vient d'augmenter. Les
// lectures et suppressions, souvent faites par Voodoo lui-même, ne comptent pas.
fn (mut w Watcher) notice(line string) !bool {
	words := line.to_upper().fields()
	if words.len < 2 || words[0] != '*' {
		return false
	}
	if words[1] == 'BYE' {
		return error('connexion fermée par le serveur')
	}
	if words.len == 3 && words[2] == 'EXPUNGE' && w.messages > 0 {
		w.messages--
	}
	if words.len == 3 && words[2] == 'EXISTS' {
		before := w.messages
		w.messages = words[1].int()
		return w.messages > before
	}
	return false
}

// wait rend la main à l'arrivée d'un message (true), ou quand `stopped` le
// demande (false) ; une erreur signale une connexion perdue.
pub fn (mut w Watcher) wait(stopped fn () bool) !bool {
	for !stopped() {
		if w.idle_tag == '' {
			before := w.messages
			tag := w.next_tag()
			w.conn.set_timeout(network_timeout)
			w.conn.write_line('${tag} IDLE')!
			w.continuation(tag)!
			w.conn.set_timeout(w.poll)
			w.idle_tag = tag
			w.idle_end = time.now().add(idle_renewal)
			if w.messages > before {
				return true
			}
		}
		if time.now() >= w.idle_end {
			before := w.messages
			// Sans réponse à DONE, la connexion est morte sans l'avoir dit.
			w.conn.set_timeout(network_timeout)
			w.conn.write_line('DONE')!
			w.finish(w.idle_tag)!
			w.idle_tag = ''
			if w.messages > before {
				return true
			}
			continue
		}
		line := w.conn.read_line() or {
			if wire.is_timeout(err) {
				continue
			}
			return err
		}
		if line.starts_with('${w.idle_tag} ') {
			return error('attente interrompue par le serveur')
		}
		if w.notice(line)! {
			return true
		}
	}
	return false
}

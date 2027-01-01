module imap

import domain
import i18n
import protocols.wire
import time

// Servers hang up after 30 minutes of waiting, some routers well before that.
const idle_renewal = 9 * time.minute
const idle_poll = 10 * time.second

// IdleUnsupported: this server cannot tell when a message arrives.
pub struct IdleUnsupported {
	Error
}

pub fn (e IdleUnsupported) msg() string {
	return i18n.tr('this server does not announce new messages')
}

// Watcher waits for new messages in the inbox (IDLE, RFC 2177), which net.imap
// does not offer. It opens the mailbox without being able to change it.
pub struct Watcher {
	config domain.ServerConfig
mut:
	conn     &wire.Connection = unsafe { nil }
	tags     int
	messages int       // count announced by the server
	idle_tag string    // current IDLE command, or empty
	idle_end time.Time // when to renew it
	poll     time.Duration = idle_poll
}

pub fn new_watcher(config domain.ServerConfig) Watcher {
	return Watcher{
		config: config
	}
}

pub fn (mut w Watcher) open(secret string) ! {
	if w.config.username != '' && w.config.security == .none {
		return error(i18n.tr('credentials not sent: the connection to this server is not encrypted'))
	}
	w.conn = wire.open(w.config, network_timeout)!
	greeting := w.conn.read_line()!
	if !greeting.to_upper().starts_with('* OK') {
		return error(i18n.tr('connection refused by the server'))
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

// log_in sends the credentials as "literals", which accept any character.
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
			// The reason for the refusal; an empty line asks for its confirmation.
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

// finish reads up to the end of the command and returns the preceding lines.
fn (mut w Watcher) finish(tag string) ![]string {
	mut lines := []string{}
	for {
		line := w.conn.read_line()!
		if line.starts_with('${tag} ') {
			if !line[tag.len + 1..].to_upper().starts_with('OK') {
				return error(i18n.tr('refused by the server: {0}', line[tag.len + 1..]))
			}
			return lines
		}
		w.notice(line)!
		lines << line
	}
	return lines
}

// continuation waits for the server's "+" go-ahead.
fn (mut w Watcher) continuation(tag string) ! {
	for {
		line := w.conn.read_line()!
		if line.starts_with('+') {
			return
		}
		if line.starts_with('${tag} ') {
			return error(i18n.tr('refused by the server: {0}', line[tag.len + 1..]))
		}
		w.notice(line)!
	}
}

// notice keeps count of the messages, and tells whether it has just gone up.
// Reads and deletions, often made by Voodoo itself, do not matter.
fn (mut w Watcher) notice(line string) !bool {
	words := line.to_upper().fields()
	if words.len < 2 || words[0] != '*' {
		return false
	}
	if words[1] == 'BYE' {
		return error(i18n.tr('connection closed by the server'))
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

// wait returns when a message arrives (true), or when `stopped` asks for it
// (false); an error means the connection was lost.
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
			// Without an answer to DONE, the connection has died silently.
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
			return error(i18n.tr('waiting interrupted by the server'))
		}
		if w.notice(line)! {
			return true
		}
	}
	return false
}

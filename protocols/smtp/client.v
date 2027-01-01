module smtp

import domain
import encoding.base64
import i18n
import protocols.wire
import time

const network_timeout = 30 * time.second
// After the message, a server may take a long time to scan it before answering.
const delivery_timeout = 5 * time.minute

pub struct SmtpClient {
pub mut:
	config domain.ServerConfig
mut:
	conn       &wire.Connection = unsafe { nil }
	extensions map[string]string // announced by the server, names in upper case
}

// net.smtp composes the message itself, with no id and no link to the one being
// replied to: this client transmits the message from compose as is.
pub fn new_smtp_client(config domain.ServerConfig) SmtpClient {
	return SmtpClient{
		config: config
	}
}

// send transmits `message` to all the recipients of the email (to, cc and bcc).
pub fn (mut c SmtpClient) send(email domain.Email, message []u8, secret string) ! {
	sender := address_of(email.from)!
	mut recipients := []string{}
	for mailbox in recipients_of(email) {
		address := address_of(mailbox)!
		if address !in recipients {
			recipients << address
		}
	}
	if recipients.len == 0 {
		return error(i18n.tr('no recipient'))
	}
	if c.config.username != '' && c.config.security == .none {
		return error(i18n.tr('credentials not sent: the connection to this server is not encrypted'))
	}
	c.conn = wire.open(c.config, network_timeout)!
	defer {
		c.conn.close()
	}
	c.greet()!
	if c.config.uses_token {
		c.log_in_with_token(secret)!
	} else if c.config.username != '' {
		c.log_in(secret)!
	}
	size := if 'SIZE' in c.extensions { ' SIZE=${message.len}' } else { '' }
	c.command('MAIL FROM:<${sender}>${size}', 250) or {
		return error(i18n.tr('sender refused: {0}', err.str()))
	}
	for address in recipients {
		c.command('RCPT TO:<${address}>', 250, 251) or {
			return error(i18n.tr('recipient refused, nothing was sent ({0}): {1}', address, err.str()))
		}
	}
	c.command('DATA', 354)!
	c.conn.write(dot_stuffed(message))!
	c.conn.set_timeout(delivery_timeout)
	c.reply(250) or {
		if err is Refusal {
			return error(i18n.tr('message refused: {0}', err.text))
		}
		return error(i18n.tr('the server did not confirm, the message may have been sent ({0})', err.str()))
	}
	// The message is accepted: nothing that follows can change its fate.
	c.conn.set_timeout(2 * time.second)
	c.command('QUIT', 221) or {}
}

fn recipients_of(email domain.Email) []domain.EmailAddress {
	mut all := email.to.clone()
	all << email.cc
	all << email.bcc
	return all
}

// greet introduces itself, after encrypting the connection if requested.
fn (mut c SmtpClient) greet() ! {
	c.reply(220)!
	c.hello()!
	if c.config.security == .starttls {
		if 'STARTTLS' !in c.extensions {
			return error(i18n.tr('this server does not offer STARTTLS'))
		}
		c.command('STARTTLS', 220)!
		c.conn.start_tls()!
		// What was announced in clear text no longer counts.
		c.hello()!
	}
}

fn (mut c SmtpClient) hello() ! {
	// A neutral address: the machine's name is none of the server's business.
	lines := c.command('EHLO [127.0.0.1]', 250)!
	c.extensions = map[string]string{}
	for line in lines[1..] {
		// Old form, still widespread: "AUTH=PLAIN".
		text := line.replace_once('AUTH=', 'AUTH ')
		c.extensions[text.all_before(' ').to_upper()] = text.all_after_first(' ').to_upper()
	}
}

fn (mut c SmtpClient) log_in(password string) ! {
	methods := c.extensions['AUTH'].fields()
	if methods.len > 0 && 'PLAIN' !in methods && 'LOGIN' !in methods {
		return error(i18n.tr('this server does not accept password sign-in ({0})', methods.join(', ')))
	}
	c.authenticate('LOGIN' in methods && 'PLAIN' !in methods, password) or {
		if err is Refusal {
			return error(i18n.tr('sign-in refused, check the username and password ({0})', err.text))
		}
		return err
	}
}

fn (mut c SmtpClient) log_in_with_token(token string) ! {
	if 'XOAUTH2' !in c.extensions['AUTH'].fields() {
		return error(i18n.tr('this server does not accept OAuth2 sign-in'))
	}
	c.command('AUTH XOAUTH2 ' + wire.xoauth2(c.config.username, token), 235) or {
		if err is Refusal {
			return wire.TokenRefused{
				reason: err.text
			}
		}
		return err
	}
}

fn (mut c SmtpClient) authenticate(in_steps bool, password string) ! {
	if in_steps {
		c.command('AUTH LOGIN', 334)!
		c.command(base64.encode_str(c.config.username), 334)!
		c.command(base64.encode_str(password), 235)!
	} else {
		c.command('AUTH PLAIN ' + base64.encode_str('\0${c.config.username}\0${password}'), 235)!
	}
}

fn (mut c SmtpClient) command(line string, expected ...int) ![]string {
	c.conn.write_line(line)!
	return c.reply(...expected)!
}

// Refusal is a negative answer from the server, as opposed to a failure.
struct Refusal {
	Error
	text string
}

fn (r Refusal) msg() string {
	return r.text
}

// reply reads an answer, on one or more lines, and returns its texts.
fn (mut c SmtpClient) reply(expected ...int) ![]string {
	mut lines := []string{}
	for {
		line := c.conn.read_line()!
		code := if line.len >= 3 { line[..3] } else { '' }
		if code.len != 3 || !code.bytes().all(it.is_digit()) || lines.len > 200 {
			return error(i18n.tr('SMTP response not understood'))
		}
		lines << if line.len > 4 { line[4..].trim_space() } else { '' }
		if line.len > 3 && line[3] == `-` {
			continue
		}
		if code.int() !in expected {
			return Refusal{
				text: '${code} ${lines.join(' ')}'.trim_space()
			}
		}
		return lines
	}
	return error('')
}

// dot_stuffed doubles a dot at the start of a line, which would announce the end
// of the message, and adds that end.
fn dot_stuffed(message []u8) []u8 {
	mut out := []u8{cap: message.len + 256}
	mut line_start := true
	for b in message {
		if line_start && b == `.` {
			out << `.`
		}
		out << b
		line_start = b == `\n`
	}
	if !line_start {
		out << '\r\n'.bytes()
	}
	out << '.\r\n'.bytes()
	return out
}

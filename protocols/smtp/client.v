module smtp

import domain
import encoding.base64
import protocols.wire
import time

const network_timeout = 30 * time.second
// Après le message, un serveur peut l'analyser longuement avant de répondre.
const delivery_timeout = 5 * time.minute

pub struct SmtpClient {
pub mut:
	config domain.ServerConfig
mut:
	conn       &wire.Connection = unsafe { nil }
	extensions map[string]string // annoncées par le serveur, nom en majuscules
}

// net.smtp compose lui-même le message, sans identifiant ni lien vers celui
// auquel on répond : ce client transmet tel quel le message de compose.
pub fn new_smtp_client(config domain.ServerConfig) SmtpClient {
	return SmtpClient{
		config: config
	}
}

// send transmet `message` à tous les destinataires de l'e-mail (to, cc et bcc).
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
		return error('aucun destinataire')
	}
	if c.config.username != '' && c.config.security == .none {
		return error('identifiants non envoyés : la connexion à ce serveur n’est pas chiffrée')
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
	c.command('MAIL FROM:<${sender}>${size}', 250) or { return error('expéditeur refusé : ${err}') }
	for address in recipients {
		c.command('RCPT TO:<${address}>', 250, 251) or {
			return error('destinataire refusé, rien n’est parti (${address}) : ${err}')
		}
	}
	c.command('DATA', 354)!
	c.conn.write(dot_stuffed(message))!
	c.conn.set_timeout(delivery_timeout)
	c.reply(250) or {
		if err is Refusal {
			return error('message refusé : ${err.text}')
		}
		return error('le serveur n’a pas confirmé, le message est peut-être parti (${err})')
	}
	// Le message est accepté : la suite ne peut plus en changer le sort.
	c.conn.set_timeout(2 * time.second)
	c.command('QUIT', 221) or {}
}

fn recipients_of(email domain.Email) []domain.EmailAddress {
	mut all := email.to.clone()
	all << email.cc
	all << email.bcc
	return all
}

// greet se présente, après avoir chiffré la connexion si c'est demandé.
fn (mut c SmtpClient) greet() ! {
	c.reply(220)!
	c.hello()!
	if c.config.security == .starttls {
		if 'STARTTLS' !in c.extensions {
			return error('ce serveur ne propose pas STARTTLS')
		}
		c.command('STARTTLS', 220)!
		c.conn.start_tls()!
		// Ce qui a été annoncé en clair ne compte plus.
		c.hello()!
	}
}

fn (mut c SmtpClient) hello() ! {
	// Une adresse neutre : le nom de la machine ne regarde pas le serveur.
	lines := c.command('EHLO [127.0.0.1]', 250)!
	c.extensions = map[string]string{}
	for line in lines[1..] {
		// Ancienne forme encore répandue : « AUTH=PLAIN ».
		text := line.replace_once('AUTH=', 'AUTH ')
		c.extensions[text.all_before(' ').to_upper()] = text.all_after_first(' ').to_upper()
	}
}

fn (mut c SmtpClient) log_in(password string) ! {
	methods := c.extensions['AUTH'].fields()
	if methods.len > 0 && 'PLAIN' !in methods && 'LOGIN' !in methods {
		return error('ce serveur n’accepte pas la connexion par mot de passe (${methods.join(', ')})')
	}
	c.authenticate('LOGIN' in methods && 'PLAIN' !in methods, password) or {
		if err is Refusal {
			return error('connexion refusée, vérifiez l’identifiant et le mot de passe (${err.text})')
		}
		return err
	}
}

fn (mut c SmtpClient) log_in_with_token(token string) ! {
	if 'XOAUTH2' !in c.extensions['AUTH'].fields() {
		return error('ce serveur n’accepte pas la connexion OAuth2')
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

// Refusal est une réponse négative du serveur, à distinguer d'une panne.
struct Refusal {
	Error
	text string
}

fn (r Refusal) msg() string {
	return r.text
}

// reply lit une réponse, sur une ou plusieurs lignes, et renvoie ses textes.
fn (mut c SmtpClient) reply(expected ...int) ![]string {
	mut lines := []string{}
	for {
		line := c.conn.read_line()!
		code := if line.len >= 3 { line[..3] } else { '' }
		if code.len != 3 || !code.bytes().all(it.is_digit()) || lines.len > 200 {
			return error('réponse SMTP incomprise')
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

// dot_stuffed double le point en tête de ligne, qui annoncerait la fin du
// message, et ajoute cette fin.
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

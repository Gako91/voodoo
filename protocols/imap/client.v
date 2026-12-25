module imap

import net
import domain

pub struct ImapClient {
pub mut:
	config  domain.ServerConfig
	is_conn bool
	conn    ?net.TcpConn
}

pub fn new_imap_client(config domain.ServerConfig) ImapClient {
	return ImapClient{
		config: config
	}
}

pub fn (mut c ImapClient) connect(password string) ! {
	// Simulation/Squelette de connexion IMAP via Socket TCP
	mut conn := net.dial_tcp('${c.config.host}:${c.config.port}')!
	c.conn = conn
	c.is_conn = true
}

pub fn (mut c ImapClient) fetch_folders() ![]domain.Folder {
	mut folders := []domain.Folder{}
	return folders
}

pub fn (mut c ImapClient) fetch_emails(folder_name string, limit int) ![]domain.Email {
	mut emails := []domain.Email{}
	return emails
}

pub fn (mut c ImapClient) disconnect() {
	if mut conn := c.conn {
		conn.close() or {}
	}
	c.is_conn = false
}

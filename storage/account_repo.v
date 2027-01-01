module storage

import domain
import i18n
import time

const account_columns = 'id, name, email_address, account_type, incoming_host, incoming_port, incoming_security, incoming_username, outgoing_host, outgoing_port, outgoing_security, outgoing_username, is_active, created_at, updated_at, caldav_url, provider, signature, carddav_url'

// AccountRepository stores the accounts, without any password.
pub struct AccountRepository {
pub mut:
	db &Database
}

pub fn new_account_repository(db &Database) AccountRepository {
	return AccountRepository{
		db: db
	}
}

pub fn (mut r AccountRepository) list_accounts() ![]domain.Account {
	rows := r.db.db.exec('SELECT ${account_columns} FROM accounts ORDER BY created_at, id;')!
	mut accounts := []domain.Account{cap: rows.len}
	for row in rows {
		v := row.vals
		provider := domain.OAuthProvider.from_string(v[16]) or {
			return error(i18n.tr('Account {0}: unknown provider "{1}"', v[0], v[16]))
		}
		uses_token := provider != .none
		accounts << domain.Account{
			id:            v[0]
			name:          v[1]
			email_address: v[2]
			account_type:  domain.AccountType.from_string(v[3]) or {
				return error(i18n.tr('Account {0}: unknown type "{1}"', v[0], v[3]))
			}
			incoming:      server_config(v[4], v[5], v[6], v[7], uses_token)!
			outgoing:      server_config(v[8], v[9], v[10], v[11], uses_token)!
			is_active:     v[12] == '1'
			created_at:    time.parse_iso8601(v[13]) or { time.now() }
			updated_at:    time.parse_iso8601(v[14]) or { time.now() }
			caldav_url:    v[15]
			provider:      provider
			signature:     v[17]
			carddav_url:   v[18]
		}
	}
	return accounts
}

fn server_config(host string, port string, security string, username string, uses_token bool) !domain.ServerConfig {
	return domain.ServerConfig{
		host:       host
		port:       port.int()
		// An unknown value must never silently turn encryption off.
		security:   domain.SecurityType.from_string(security) or {
			return error(i18n.tr('Unknown connection security "{0}"', security))
		}
		username:   username
		uses_token: uses_token
	}
}

pub fn (mut r AccountRepository) save_account(a domain.Account) ! {
	if a.id == '' {
		return error(i18n.tr('Account without an identifier'))
	}
	r.db.db.exec_param_many('INSERT OR REPLACE INTO accounts (${account_columns}) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);', [
		a.id,
		a.name,
		a.email_address,
		a.account_type.str(),
		a.incoming.host,
		a.incoming.port.str(),
		a.incoming.security.str(),
		a.incoming.username,
		a.outgoing.host,
		a.outgoing.port.str(),
		a.outgoing.security.str(),
		a.outgoing.username,
		if a.is_active { '1' } else { '0' },
		a.created_at.format_ss(),
		a.updated_at.format_ss(),
		a.caldav_url,
		a.provider.str(),
		a.signature,
		a.carddav_url,
	])!
}

pub fn (mut r AccountRepository) delete_account(id string) ! {
	r.db.db.exec_param('DELETE FROM accounts WHERE id = ?;', id)!
}

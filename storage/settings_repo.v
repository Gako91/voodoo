module storage

// get_setting returns the setting `key`, or an empty string if it is missing.
pub fn (mut d Database) get_setting(key string) !string {
	rows := d.db.exec_param('SELECT value FROM settings WHERE key = ?;', key)!
	return if rows.len == 0 { '' } else { rows[0].vals[0] }
}

pub fn (mut d Database) set_setting(key string, value string) ! {
	d.db.exec_param_many('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?);', [
		key,
		value,
	])!
}

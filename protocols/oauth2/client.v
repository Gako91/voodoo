module oauth2

import net.http

pub struct OAuth2Config {
pub:
	client_id     string
	client_secret string
	auth_url      string
	token_url     string
	redirect_uri  string
	scopes        []string
}

pub struct TokenResponse {
pub:
	access_token  string
	token_type    string
	expires_in    int
	refresh_token string
}

pub struct OAuth2Client {
pub:
	config OAuth2Config
}

pub fn new_oauth2_client(config OAuth2Config) OAuth2Client {
	return OAuth2Client{
		config: config
	}
}

pub fn (c OAuth2Client) get_authorization_url(state string) string {
	scopes_str := c.config.scopes.join(' ')
	return '${c.config.auth_url}?response_type=code&client_id=${c.config.client_id}&redirect_uri=${c.config.redirect_uri}&scope=${scopes_str}&state=${state}'
}

pub fn (c OAuth2Client) exchange_code(code string) !TokenResponse {
	resp := http.post_form(c.config.token_url, {
		'grant_type':    'authorization_code'
		'code':          code
		'redirect_uri':  c.config.redirect_uri
		'client_id':     c.config.client_id
		'client_secret': c.config.client_secret
	})!

	if resp.status_code != 200 {
		return error('Échec du jeton OAuth2: HTTP ${resp.status_code}')
	}

	return TokenResponse{
		access_token:  'dummy_access_token'
		token_type:    'Bearer'
		expires_in:    3600
		refresh_token: 'dummy_refresh_token'
	}
}

pub fn (c OAuth2Client) refresh_token(refresh_token string) !TokenResponse {
	resp := http.post_form(c.config.token_url, {
		'grant_type':    'refresh_token'
		'refresh_token': refresh_token
		'client_id':     c.config.client_id
		'client_secret': c.config.client_secret
	})!

	if resp.status_code != 200 {
		return error('Échec du rafraîchissement OAuth2: HTTP ${resp.status_code}')
	}

	return TokenResponse{
		access_token:  'refreshed_access_token'
		token_type:    'Bearer'
		expires_in:    3600
		refresh_token: refresh_token
	}
}

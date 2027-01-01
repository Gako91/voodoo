module wire

import encoding.base64
import i18n

// TokenRefused: the mail server does not accept the OAuth2 token.
pub struct TokenRefused {
	Error
pub:
	reason string
}

pub fn (e TokenRefused) msg() string {
	if e.reason == '' {
		return i18n.tr('sign-in refused, reconnect the account in the settings')
	}
	return i18n.tr('sign-in refused, reconnect the account in the settings ({0})', e.reason)
}

// xoauth2 builds the authentication string expected by Google and Microsoft.
pub fn xoauth2(username string, token string) string {
	return base64.encode_str('user=${username}\x01auth=Bearer ${token}\x01\x01')
}

module wire

import encoding.base64

// TokenRefused : le serveur de courrier n'accepte pas le jeton OAuth2.
pub struct TokenRefused {
	Error
pub:
	reason string
}

pub fn (e TokenRefused) msg() string {
	detail := if e.reason == '' { '' } else { ' (${e.reason})' }
	return 'connexion refusée, reconnectez le compte dans les paramètres${detail}'
}

// xoauth2 compose l'identification attendue par Google et Microsoft.
pub fn xoauth2(username string, token string) string {
	return base64.encode_str('user=${username}\x01auth=Bearer ${token}\x01\x01')
}

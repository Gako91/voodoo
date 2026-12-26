// Module oauth : connexion d'un compte dans le navigateur (OAuth 2.0 avec PKCE,
// RFC 8252), puis échange et renouvellement des jetons.
module oauth

import domain
import net.urllib

// Provider décrit un service ; `scopes` ne demande que ce que Voodoo utilise.
pub struct Provider {
pub:
	kind      domain.OAuthProvider
	auth_url  string
	token_url string
	redirect  string // hôte de retour, sans le port
	scopes    []string
	// Agendas et contacts de Microsoft : un autre service, donc un autre jeton.
	graph_scopes []string
	needs_secret bool
}

const gmail_scope = 'https://mail.google.com/'
const graph_url = 'https://graph.microsoft.com/v1.0/me'
const google_calendar_scope = 'https://www.googleapis.com/auth/calendar'

pub fn provider(kind domain.OAuthProvider) !Provider {
	return match kind {
		.none {
			error('ce compte utilise un mot de passe')
		}
		.google {
			Provider{
				kind:         kind
				// Sans « consent », Google peut ne pas redonner de jeton durable.
				auth_url:     'https://accounts.google.com/o/oauth2/v2/auth?access_type=offline&prompt=consent'
				token_url:    'https://oauth2.googleapis.com/token'
				redirect:     'http://127.0.0.1'
				scopes:       ['openid', 'email', gmail_scope, google_calendar_scope]
				needs_secret: true
			}
		}
		.microsoft {
			Provider{
				kind:         kind
				auth_url:     'https://login.microsoftonline.com/common/oauth2/v2.0/authorize?prompt=select_account'
				token_url:    'https://login.microsoftonline.com/common/oauth2/v2.0/token'
				// Seul « localhost » peut être déclaré avec un port libre.
				redirect:     'http://localhost'
				scopes:       ['openid', 'email', 'profile', 'offline_access',
					'https://outlook.office.com/IMAP.AccessAsUser.All',
					'https://outlook.office.com/SMTP.Send']
				graph_scopes: [
					'https://graph.microsoft.com/Calendars.ReadWrite',
					'https://graph.microsoft.com/Contacts.ReadWrite',
				]
			}
		}
	}
}

// configure applique à un compte les serveurs du fournisseur.
pub fn configure(base domain.Account, kind domain.OAuthProvider, session Session) domain.Account {
	imap_host, smtp_host, smtp_port, smtp_security := if kind == .google {
		'imap.gmail.com', 'smtp.gmail.com', 465, domain.SecurityType.ssl_tls
	} else {
		'outlook.office365.com', 'smtp.office365.com', 587, domain.SecurityType.starttls
	}
	return domain.Account{
		...base
		email_address: session.email
		account_type:  .imap_smtp
		provider:      kind
		incoming:      domain.ServerConfig{
			host:       imap_host
			port:       993
			security:   .ssl_tls
			username:   session.username
			uses_token: true
		}
		outgoing:      domain.ServerConfig{
			host:       smtp_host
			port:       smtp_port
			security:   smtp_security
			username:   session.username
			uses_token: true
		}
		caldav_url:    if !session.reads_calendars {
			''
		} else if kind == .microsoft {
			graph_url
		} else {
			'https://apidata.googleusercontent.com/caldav/v2/${urllib.path_escape(session.email)}/user'
		}
		is_active:     true
	}
}

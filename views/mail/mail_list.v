module mail

import domain
import views.markup

pub struct MailListView {}

pub fn render_mail_list(emails []domain.Email) string {
	mut out := '<section class="messages"><h1>MESSAGES</h1>'

	default_emails := [
		domain.Email{
			id:        '1'
			subject:   'Bienvenue sur Voodoo'
			from:      domain.EmailAddress{ name: 'Équipe Voodoo', address: 'welcome@voodoo.mail' }
			body_text: 'Votre client de messagerie moderne et épuré est prêt.'
		},
		domain.Email{
			id:        '2'
			subject:   'Mise à jour du projet'
			from:      domain.EmailAddress{ name: 'Alexandre', address: 'alex@company.com' }
			body_text: 'Les nouvelles fonctionnalités de synchronisation sont activées.'
		},
	]

	email_list := if emails.len > 0 { emails } else { default_emails }

	for email in email_list {
		out += '<button class="message" data-event="email_${markup.esc(email.id)}">${markup.esc(email.from.name)} - ${markup.esc(email.subject)}</button>'
	}
	return out + '</section>'
}

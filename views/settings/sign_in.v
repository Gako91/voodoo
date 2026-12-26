module settings

import app
import domain
import views.markup

// render_sign_in demande l'identifiant de Voodoo chez le fournisseur, puis fait
// patienter pendant la connexion dans le navigateur.
fn render_sign_in(sign_in app.SignIn) string {
	label := sign_in.provider.label()
	mut out := '<section class="page"><header class="bar"><h1>Se connecter avec ${label}</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>Annuler</button>'
	if sign_in.is_waiting {
		return out +
			'</header><div class="settings form" id="sign_in_wait" data-scroll><p role="status">Terminez la connexion dans votre navigateur, puis revenez ici.</p><p class="muted">La page ne s’est pas ouverte, ou vous l’avez fermée ? Annulez, puis recommencez.</p></div></section>'
	}
	out += '<button class="btn primary" data-event="btn_sign_in" data-submit>Continuer</button></header><div class="settings form" id="sign_in_setup" data-scroll>'
	out += '<p>${label} demande que chaque application soit déclarée. Cette étape n’est à faire qu’une fois.</p>'
	out += '<ol>' + setup_steps(sign_in.provider).map('<li>${it}</li>').join('') + '</ol>'
	out += markup.field(
		name:      'account_client_id'
		label:     'Identifiant client'
		value:     sign_in.client_id
		autofocus: true
	)
	if sign_in.provider == .google {
		// Sans attribut name : le script ne l'envoie qu'avec « Continuer ».
		keep := if sign_in.client_id == '' { '' } else { 'Vide : inchangé' }
		out += '<div class="field"><label for="account_password">Code secret du client</label><input id="account_password" type="password" placeholder="${keep}" data-keep></div>'
		out += '<p class="muted">Le code secret est gardé dans le trousseau de votre système.</p>'
	}
	return out + '</div></section>'
}

fn setup_steps(provider domain.OAuthProvider) []string {
	return if provider == .google {
		[
			'Sur console.cloud.google.com, créez un projet et activez « Gmail API » et « CalDAV API ».',
			'Dans « Google Auth Platform », choisissez le type « Externe » et ajoutez votre adresse aux utilisateurs test.',
			'Créez un client OAuth de type « Application de bureau », puis copiez son identifiant et son code secret.',
			'Tant que le projet reste « En test », Google demande de se reconnecter tous les 7 jours. « Publier l’application » lève cette limite.',
		]
	} else {
		[
			'Sur entra.microsoft.com, ouvrez « Inscriptions d’applications » et créez-en une, ouverte aux comptes professionnels et personnels.',
			'Dans « Authentification », ajoutez la plateforme « Applications mobiles et de bureau » avec l’adresse http://localhost.',
			'Copiez l’« ID d’application (client) ». Aucun code secret n’est nécessaire.',
		]
	}
}

fn render_sign_in_choice() string {
	return '<fieldset><legend>Gmail ou Outlook</legend><p class="muted">Sans mot de passe : la connexion se fait dans votre navigateur.</p><div class="choices"><button class="btn" data-event="sign_in_google">Se connecter avec Google</button><button class="btn" data-event="sign_in_microsoft">Se connecter avec Microsoft</button></div></fieldset>'
}

// render_provider_account modifie un compte connecté par un fournisseur, dont
// les serveurs sont déjà connus.
fn render_provider_account(form domain.AccountForm) string {
	mut out := '<section class="page"><header class="bar"><h1>Modifier le compte</h1><span class="spacer"></span>'
	out += '<button class="btn quiet" data-event="btn_cancel_account" data-cancel>Annuler</button>'
	out += '<button class="btn primary" data-event="btn_save_account" data-submit>Enregistrer</button></header><div class="settings form" id="account_editor" data-scroll>'
	out += markup.field(
		name:      'account_name'
		label:     'Nom affiché'
		value:     form.name
		autofocus: true
	)
	out += render_signature(form.signature)
	out += '<fieldset><legend>Connexion</legend><p>${markup.esc(form.email)}, connecté avec ${form.provider.label()}.</p>'
	if form.provider == .microsoft && form.caldav_url == '' {
		out += '<p>Reconnectez-vous pour ajouter vos agendas et vos contacts Outlook. Le courrier fonctionne sans cela.</p>'
	}
	return out +
		'<div class="choices"><button class="btn" data-event="reconnect_${markup.esc(form.id)}">Se reconnecter</button></div></fieldset></div></section>'
}

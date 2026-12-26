module settings

import app

const shortcuts = [
	['N', 'Nouveau message'],
	['1 à 4', 'Changer de section'],
	['/', 'Filtrer la liste, puis Entrée pour chercher partout'],
	['↑ ↓', 'Parcourir la liste'],
	['R', 'Répondre'],
	['A', 'Répondre à tous'],
	['F', 'Transférer'],
	['Suppr', 'Supprimer le message'],
	['F5', 'Actualiser le courrier'],
	['Ctrl Entrée', 'Envoyer ou enregistrer'],
	['Échap', 'Fermer le message ou le formulaire'],
]

pub fn render_preferences(state app.AppState) string {
	mut out := '<section><header><h2>Apparence</h2></header><div class="segments" role="group" aria-label="Thème">'
	for value, label in {
		'system': 'Système'
		'light':  'Clair'
		'dark':   'Sombre'
	} {
		out += '<button id="theme_${value}" data-event="theme_${value}" aria-pressed="${value == state.theme.str()}">${label}</button>'
	}
	out += '</div></section><section><header><h2>Notifications</h2></header><div class="stack"><p class="muted">Annoncer l’arrivée d’un message, avec son expéditeur et son sujet.</p><div class="segments" role="group" aria-label="Notifications">'
	for value, label in {
		'on':  'Activées'
		'off': 'Désactivées'
	} {
		out += '<button id="notify_${value}" data-event="notify_${value}" aria-pressed="${(value == 'on') == state.notifies}">${label}</button>'
	}
	out += '</div></div></section><section><header><h2>Raccourcis clavier</h2></header><dl class="keys">'
	for shortcut in shortcuts {
		out += '<div><dt><kbd>${shortcut[0]}</kbd></dt><dd>${shortcut[1]}</dd></div>'
	}
	return out +
		'</dl></section><section><header><h2>Visite guidée</h2><button class="btn" id="btn_tour" data-event="btn_tour">Lancer</button></header><p class="muted">Les principales fonctions, montrées sur des messages fictifs.</p></section>'
}

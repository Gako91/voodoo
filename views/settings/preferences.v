module settings

import app

const shortcuts = [
	['N', 'Nouveau message'],
	['1 à 4', 'Changer de section'],
	['/', 'Filtrer la liste'],
	['↑ ↓', 'Parcourir la liste'],
	['R', 'Répondre'],
	['Suppr', 'Supprimer le message'],
	['F5', 'Actualiser le courrier'],
	['Ctrl Entrée', 'Envoyer ou enregistrer'],
	['Échap', 'Fermer le message ou le formulaire'],
]

pub fn render_preferences(theme app.Theme) string {
	mut out := '<section><header><h2>Apparence</h2></header><div class="segments" role="group" aria-label="Thème">'
	for value, label in {
		'system': 'Système'
		'light':  'Clair'
		'dark':   'Sombre'
	} {
		out += '<button id="theme_${value}" data-event="theme_${value}" aria-pressed="${value == theme.str()}">${label}</button>'
	}
	out += '</div></section><section><header><h2>Raccourcis clavier</h2></header><dl class="keys">'
	for shortcut in shortcuts {
		out += '<div><dt><kbd>${shortcut[0]}</kbd></dt><dd>${shortcut[1]}</dd></div>'
	}
	return out + '</dl></section>'
}

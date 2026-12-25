module markup

import encoding.html

// esc échappe un texte pour l'insérer dans du HTML, y compris entre guillemets
// dans un attribut. Toute donnée externe (sujet, nom, corps...) doit y passer.
pub fn esc(text string) string {
	return html.escape(text, quote: true)
}

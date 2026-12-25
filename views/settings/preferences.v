module settings

pub struct PreferencesView {}

pub fn render_preferences() string {
	return '<section class="pane"><header><h1>🎨  PRÉFÉRENCES ET APPARENCE</h1></header>' +
		'<button class="btn neutral" data-event="btn_toggle_theme">Changer le thème (Clair / Sombre)</button></section>'
}

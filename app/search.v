module app

pub fn (s AppState) is_searching() bool {
	return s.search != ''
}

// find_mail cherche dans tous les dossiers déjà reçus ; un texte vide revient au dossier.
fn (mut a App) find_mail(text string) {
	a.state.set_view(.mail)
	a.state.search = text.trim_space()
	a.state.list_limit = emails_per_page
	a.state.selected_email_id = ''
}

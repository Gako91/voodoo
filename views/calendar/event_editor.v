module calendar

pub struct EventEditorView {}

pub fn render_event_editor() string {
	mut out := '<section class="pane"><header><h1>NOUVEL ÉVÉNEMENT</h1></header>'
	out += '<input class="field" id="event_title" type="text" placeholder="Titre de l\'événement">'
	out += '<input class="field" id="event_location" type="text" placeholder="Lieu">'
	out += '<button class="btn success" data-event="btn_save_event">Enregistrer</button></section>'
	return out
}

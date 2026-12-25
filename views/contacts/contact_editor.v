module contacts

pub struct ContactEditorView {}

pub fn render_contact_editor() string {
	mut out := '<section class="pane"><header><h1>NOUVEAU CONTACT</h1></header>'
	out += '<input class="field" id="contact_first_name" type="text" placeholder="Prénom">'
	out += '<input class="field" id="contact_last_name" type="text" placeholder="Nom">'
	out += '<button class="btn success" data-event="btn_save_contact">Enregistrer</button></section>'
	return out
}

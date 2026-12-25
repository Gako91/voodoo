module mail

pub struct ComposeMailView {}

pub fn render_compose_view() string {
	mut out := '<section class="pane"><header><h1>NOUVEAU MESSAGE</h1></header>'
	out += '<input class="field" id="compose_to" type="email" placeholder="À (email)">'
	out += '<input class="field" id="compose_subject" type="text" placeholder="Sujet">'
	out += '<button class="btn primary" data-event="btn_send_mail">Envoyer</button></section>'
	return out
}

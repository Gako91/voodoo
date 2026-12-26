module views

import app
import views.markup

// render_tour montre l'étape en cours par-dessus la page ; le script place le
// cadre et la bulle près de la zone décrite.
fn render_tour(state app.AppState) string {
	if state.tour_step < 0 {
		return ''
	}
	index := state.tour_step
	step := app.tour_steps[index]
	is_last := index == app.tour_steps.len - 1
	mut out := '<div class="tour" id="tour" data-target="${markup.esc(step.target)}">'
	if step.is_click {
		out += '<button class="spot" id="tour_spot" data-event="tour_step_${index + 1}" tabindex="-1" aria-label="${step.title}"></button>'
	} else {
		out += '<div class="spot" id="tour_spot"></div>'
	}
	out += '<section class="bubble" id="tour_bubble" role="dialog" aria-modal="true" aria-labelledby="tour_title" aria-describedby="tour_text">'
	out += '<h2 id="tour_title">${step.title}</h2><p id="tour_text">${step.text}</p><footer><span class="muted">${index + 1} sur ${app.tour_steps.len}</span><span class="spacer"></span>'
	if !is_last {
		out += '<button class="btn quiet" data-event="tour_end">Quitter</button>'
	}
	if index > 0 {
		out += '<button class="btn" data-event="tour_step_${index - 1}" data-tour="back">Précédent</button>'
	}
	if !is_last {
		label := if index == 0 { 'Commencer' } else { 'Suivant' }
		out += '<button class="btn primary" id="tour_main" data-event="tour_step_${index + 1}" data-tour="next">${label}</button>'
	} else if state.tour_has_account {
		out += '<button class="btn primary" id="tour_main" data-event="tour_end">Terminer</button>'
	} else {
		out += '<button class="btn" data-event="tour_end">Terminer</button><button class="btn primary" id="tour_main" data-event="tour_add_account">Ajouter un compte</button>'
	}
	return out + '</footer></section></div>'
}

module views

import app
import i18n
import views.markup

// render_tour shows the current step on top of the page; the script places the frame
// and the bubble near the described area.
fn render_tour(state app.AppState) string {
	if state.tour_step < 0 {
		return ''
	}
	index := state.tour_step
	step := app.tour_steps[index]
	is_last := index == app.tour_steps.len - 1
	mut out := '<div class="tour" id="tour" data-target="${markup.esc(step.target)}">'
	if step.is_click {
		out += '<button class="spot" id="tour_spot" data-event="tour_step_${index + 1}" tabindex="-1" aria-label="${i18n.tr(step.title)}"></button>'
	} else {
		out += '<div class="spot" id="tour_spot"></div>'
	}
	out += '<section class="bubble" id="tour_bubble" role="dialog" aria-modal="true" aria-labelledby="tour_title" aria-describedby="tour_text">'
	out += '<h2 id="tour_title">${i18n.tr(step.title)}</h2><p id="tour_text">${i18n.tr(step.text)}</p><footer><span class="muted">${i18n.tr('{0} of {1}', (index + 1).str(), app.tour_steps.len.str())}</span><span class="spacer"></span>'
	if !is_last {
		out += '<button class="btn quiet" data-event="tour_end">${i18n.tr('Exit')}</button>'
	}
	if index > 0 {
		out += '<button class="btn" data-event="tour_step_${index - 1}" data-tour="back">${i18n.tr('Previous')}</button>'
	}
	if !is_last {
		label := if index == 0 { i18n.tr('Begin') } else { i18n.tr('Next') }
		out += '<button class="btn primary" id="tour_main" data-event="tour_step_${index + 1}" data-tour="next">${label}</button>'
	} else if state.tour_has_account {
		out += '<button class="btn primary" id="tour_main" data-event="tour_end">${i18n.tr('Finish')}</button>'
	} else {
		out += '<button class="btn" data-event="tour_end">${i18n.tr('Finish')}</button><button class="btn primary" id="tour_main" data-event="tour_add_account">${i18n.tr('Add an account')}</button>'
	}
	return out + '</footer></section></div>'
}

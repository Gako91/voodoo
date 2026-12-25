module views

import app
import domain
import views.mail

fn test_each_view_renders() {
	mut state := app.new_app_state()
	for mode, expected in {
		'mail':     'MESSAGES'
		'calendar': 'CALENDRIER'
		'contacts': 'CARNET'
		'settings': 'COMPTES'
	} {
		state.set_view(match mode {
			'calendar' { app.ViewMode.calendar }
			'contacts' { app.ViewMode.contacts }
			'settings' { app.ViewMode.settings }
			else { app.ViewMode.mail }
		})
		out := render_shell(state)
		assert out.contains(expected)
		assert out.contains('class="nav active" data-event="nav_${mode}"')
	}
}

fn test_external_text_is_escaped() {
	email := domain.Email{
		id:      '1" onclick="x'
		subject: '<img src=x onerror="alert(1)">'
	}
	for out in [mail.render_mail_list([email]), mail.render_mail_view(email)] {
		assert !out.contains('<img')
		assert !out.contains('" onclick="')
	}
	mut state := app.new_app_state()
	state.set_status('<b>x</b>')
	assert !render_shell(state).contains('<b>')
}

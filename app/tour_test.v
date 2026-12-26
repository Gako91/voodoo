module app

import domain

fn test_tour_opens_once_and_only_without_account() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	assert a.wants_tour()
	mut tour := a.start_tour()!
	assert !a.wants_tour()
	assert !tour.app.state.tour_has_account
	tour.close()
	assert !tour.is_open
	tour.close()

	mut b := new_application(':memory:')!
	defer {
		b.close()
	}
	b.save_account(domain.Account{ id: 'a', email_address: 'a@x.fr' })!
	assert !b.wants_tour()
}

fn test_tour_leaves_user_data_alone() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	a.save_account(domain.Account{ id: 'a', email_address: 'a@x.fr' })!
	a.handle('btn_compose')
	a.apply_fields({
		'compose_body': 'à garder'
	})
	a.save_draft()!
	mut tour := a.start_tour()!
	defer {
		tour.close()
	}
	assert tour.app.state.tour_has_account
	for i, step in tour_steps {
		tour.handle('tour_step_${i}')
		assert tour.app.state.tour_step == i
		assert tour.app.state.status_message == '', step.title
	}
	// Les autres événements ne font rien, un numéro inconnu non plus.
	for event in ['btn_send_mail', 'btn_delete_mail', 'nav_mail', 'tour_step_99', 'tour_step_-1'] {
		tour.handle(event)
		assert tour.app.state.tour_step == tour_steps.len - 1
		assert tour.app.state.current_view == .contacts
	}
	assert a.state.accounts.map(it.id) == ['a']
	assert a.state.draft.body == 'à garder' && a.db.load_draft()!.body == 'à garder'
}

fn test_each_step_can_be_reached_from_any_other() {
	mut a := new_application(':memory:')!
	defer {
		a.close()
	}
	mut tour := a.start_tour()!
	defer {
		tour.close()
	}
	for from in 0 .. tour_steps.len {
		tour.handle('tour_step_${from}')
		tour.handle('tour_step_1')
		assert tour.app.state.current_view == .mail && !tour.app.state.unread_only
		assert tour.app.state.selected_email_id == ''
		assert tour.app.state.emails.any(it.id == 'demo-0')
		tour.handle('tour_step_2')
		assert tour.app.state.opened_email?.id == 'demo-0'
	}
}

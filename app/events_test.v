module app

fn test_contact_is_created_edited_and_deleted() {
	mut a := new_application(':memory:')!
	a.handle('nav_contacts')
	a.handle('btn_add_contact')
	a.handle('btn_save_contact')
	assert a.state.status_kind == .error
	assert a.state.editing_contact

	a.handle('btn_more_emails')
	a.apply_fields({
		'contact_first_name':    'Zoé'
		'contact_email_0':       'zoe@example.com'
		'contact_email_label_1': 'Perso'
		'contact_email_1':       'z@example.com'
		'contact_email_9':       'ignoré'
	})
	a.handle('btn_save_contact')
	assert a.state.status_kind == .success
	assert a.state.contacts.len == 1
	assert a.state.contacts[0].emails.map(it.address) == ['zoe@example.com', 'z@example.com']

	a.handle('btn_edit_contact')
	a.apply_fields({
		'contact_last_name': 'Martin'
	})
	a.handle('btn_save_contact')
	assert a.state.contacts.len == 1
	assert a.state.contacts[0].full_name() == 'Zoé Martin'

	a.handle('btn_delete_contact')
	assert a.state.contacts.len == 0
}

fn test_event_is_created_edited_and_deleted() {
	mut a := new_application(':memory:')!
	a.handle('nav_calendar')
	a.handle('day_2027-03-14')
	a.apply_fields({
		'event_title':    'Revue'
		'event_end_time': '08:00'
	})
	a.handle('btn_save_event')
	assert a.state.status_kind == .error, 'la fin précède le début'
	a.apply_fields({
		'event_end_time': '11:30'
	})
	a.handle('btn_save_event')
	assert a.state.events.len == 1
	event := a.state.events[0]
	assert event.start_time.format_ss() == '2027-03-14 09:00:00'
	assert event.end_time.format_ss() == '2027-03-14 11:30:00'
	assert event.status == .confirmed
	assert a.state.month.month == 3

	a.handle('event_${event.id}')
	assert a.state.event_form.start_date == '2027-03-14'
	a.handle('btn_delete_event')
	assert a.state.events.len == 0
}

fn test_months_wrap_around_years() {
	mut a := new_application(':memory:')!
	a.handle('day_2026-12-01')
	a.apply_fields({
		'event_title': 'x'
	})
	a.handle('btn_save_event')
	a.handle('cal_next')
	assert '${a.state.month.year}-${a.state.month.month}' == '2027-1'
	a.handle('cal_prev')
	assert '${a.state.month.year}-${a.state.month.month}' == '2026-12'
}

fn test_reading_and_replying() {
	mut a := new_application(':memory:')!
	a.load_demo()!
	assert a.state.unread['inbox'] == 2
	a.handle('email_demo-0')
	assert a.state.unread['inbox'] == 1
	a.handle('btn_reply')
	assert a.state.draft.to == 'alex@example.com'
	assert a.state.draft.subject == 'Re: Mise à jour du projet'
	// Un brouillon commencé n'est jamais écrasé.
	a.handle('nav_mail')
	a.handle('email_demo-2')
	a.handle('btn_reply')
	assert a.state.draft.to == 'alex@example.com'
}

fn test_theme_is_remembered() {
	mut a := new_application(':memory:')!
	a.handle('theme_dark')
	assert a.state.theme == .dark
	assert a.db.get_setting('theme')! == 'dark'
	a.handle('theme_rose')
	assert a.state.theme == .dark
}

fn test_unsaved_forms_are_not_lost() {
	mut a := new_application(':memory:')!
	a.load_demo()!
	a.handle('nav_contacts')
	a.handle('contact_demo-0')
	a.handle('btn_edit_contact')
	a.handle('contact_demo-1')
	assert a.state.selected_contact_id == 'demo-1', 'rien de saisi : on change de fiche'
	a.handle('btn_edit_contact')
	a.apply_fields({
		'contact_email_0': 'nouvelle@example.com'
	})
	a.handle('contact_demo-0')
	assert a.state.status_kind == .error
	assert a.state.contact_form.emails[0].address == 'nouvelle@example.com'

	a.handle('nav_calendar')
	a.handle('day_2027-01-05')
	a.apply_fields({
		'event_title': 'Visite'
	})
	a.handle('day_2027-01-06')
	assert a.state.event_form.title == 'Visite'
	assert a.state.event_form.start_date == '2027-01-06'
	a.handle('event_demo-0')
	assert a.state.event_form.title == 'Visite'
}

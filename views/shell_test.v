module views

import app
import domain
import i18n
import views.mail

const hostile = '"><img src=x onerror="alert(1)">'

fn hostile_state() app.AppState {
	mut state := app.new_app_state()
	state.emails = [
		domain.Email{ id: hostile, subject: hostile, body_text: hostile, from: domain.EmailAddress{hostile, hostile} },
	]
	state.selected_email_id = hostile
	state.opened_email = domain.Email{
		...state.emails[0]
		to:          [domain.EmailAddress{hostile, hostile}]
		attachments: [domain.Attachment{ filename: hostile }]
	}
	state.folders = [domain.Folder{ id: hostile, name: hostile, account_id: hostile, folder_type: .custom }]
	state.selected_folder_id = hostile
	state.sync_error = hostile
	state.contacts = [
		domain.Contact{
			id:            hostile
			first_name:    hostile
			organization:  hostile
			notes:         hostile
			emails:        [domain.ContactEmail{ label: hostile, address: hostile }]
			phone_numbers: [domain.PhoneNumber{ label: hostile, number: hostile }]
			addresses:     [domain.Address{ label: hostile, city: hostile }]
		},
	]
	state.selected_contact_id = hostile
	state.events = [
		domain.Event{ id: hostile, title: hostile, location: hostile, start_time: state.month, end_time: state.month },
	]
	state.accounts = [domain.Account{ id: hostile, name: hostile, email_address: hostile, incoming: domain.ServerConfig{ host: 'imap.example.com' } }]
	state.accounts[0].caldav_url = hostile
	state.accounts[0].carddav_url = hostile
	state.contacts[0].account_id = hostile
	state.contacts[0].book_id = hostile
	state.books = [domain.AddressBook{ id: hostile, account_id: hostile, name: hostile, can_edit: true }]
	state.account_form = domain.AccountForm{ caldav_url: hostile, carddav_url: hostile, signature: '</textarea>${hostile}' }
	state.upcoming = state.events
	state.calendars = [domain.Calendar{ id: 'c', name: hostile, color: hostile }]
	state.calendar_error = hostile
	state.draft = domain.Draft{ account_id: 'x', to: hostile, cc: hostile, bcc: hostile, subject: hostile, body: '</textarea>${hostile}', attachments: [domain.Attachment{ filename: hostile }] }
	state.contact_form = domain.new_contact_form(state.contacts[0])
	state.contact_form.account_id = hostile
	state.event_form = domain.EventForm{ title: hostile, location: hostile, description: '</textarea>${hostile}' }
	state.set_error(hostile)
	return state
}

fn test_sign_in_escapes_external_text() {
	for provider in [domain.OAuthProvider.google, .microsoft] {
		mut state := hostile_state()
		state.set_view(.settings)
		state.sign_in = app.SignIn{
			provider:  provider
			client_id: hostile
		}
		setup := render_shell(state)
		assert !setup.contains('<img') && setup.contains('&lt;img')
		assert !setup.contains('data-signin')
		state.sign_in = app.SignIn{
			provider:   provider
			is_waiting: true
		}
		assert render_shell(state).contains('data-signin')

		state.sign_in = none
		state.adding_account = true
		state.account_form = domain.AccountForm{
			id:        hostile
			provider:  provider
			email:     hostile
			name:      hostile
			signature: '</textarea>${hostile}'
		}
		editor := render_shell(state)
		assert !editor.contains('<img') && editor.contains('&lt;img')
		assert !editor.contains('account_password'), 'no password to enter'
	}
}

fn test_every_view_escapes_external_text() {
	for mode in [app.ViewMode.mail, .compose, .calendar, .contacts, .settings] {
		for editing in [false, true] {
			mut state := hostile_state()
			state.set_view(mode)
			state.editing_contact = editing
			state.editing_event = editing
			out := render_shell(state)
			assert !out.contains('<img'), '${mode} ${editing}'
			assert out.contains('&lt;img'), '${mode} ${editing}'
		}
	}
}

fn test_empty_views_render() {
	mut state := app.new_app_state()
	for mode, expected in {
		'mail':     'Welcome'
		'calendar': 'Nothing planned'
		'contacts': 'No contacts'
		'settings': 'Add an account'
	} {
		state.set_view(app.ViewMode.from_string(mode) or { panic(mode) })
		assert render_shell(state).contains(expected)
	}
}

fn test_compose_is_frozen_while_sending() {
	mut state := app.new_app_state()
	state.set_view(.compose)
	state.is_busy = true
	assert render_shell(state).contains('title="Ctrl+Enter" disabled')
}

fn test_folder_tabs_follow_the_selected_account() {
	mut state := app.new_app_state()
	state.accounts = [domain.Account{ id: 'a', email_address: 'a@x.fr' },
		domain.Account{ id: 'b', email_address: 'b@x.fr' }]
	state.folders = [
		domain.Folder{ id: 'a/in', account_id: 'a', folder_type: .inbox },
		domain.Folder{ id: 'b/in', account_id: 'b', folder_type: .inbox },
		domain.Folder{ id: 'b/personal', account_id: 'b', name: 'Personal', folder_type: .custom },
	]
	state.selected_folder_id = 'b/personal'
	state.unread = {
		'a/in': 2
		'b/in': 3
	}
	out := render_shell(state)
	assert out.contains('id="tab_b/in"')
	assert !out.contains('id="tab_a/in"')
	assert out.contains('id="choice_b/personal"')
	assert out.contains('aria-label="Inbox, 3 unread"')
	assert out.contains('<span class="tip" aria-hidden="true">Inbox</span>')
	assert out.contains('Shown account: b@x.fr')
	assert out.contains('id="account_a" data-event="folder_a/in"')
	assert out.contains('2 unread in the other accounts')
	assert out.contains('id="account_b" data-event="folder_b/in" aria-current="true"')
	state.accounts = state.accounts[1..]
	assert !render_shell(state).contains('id="account_menu"'), 'useless with a single account'
	assert out.contains('<span class="badge">5<')
}

// Without a bounded row, a long message overflows the window and nothing scrolls.
fn test_shell_height_is_bounded_by_the_window() {
	rule := style_css.all_after('.shell {').all_before('}')
	assert rule.contains('grid-template: minmax(0, 1fr) /')
	assert rule.contains('height: 100%')
}

fn test_attachments_come_before_recipients() {
	mut state := app.new_app_state()
	state.opened_email = domain.Email{
		id:          'm1'
		to:          [domain.EmailAddress{
			address: 'dest@example.com'
		}]
		attachments: [domain.Attachment{
			id:       '2'
			filename: 'quote.pdf'
		}]
	}
	html := render_shell(state)
	file := html.index('data-event="download_0"') or { -1 }
	recipient := html.index('dest@example.com') or { -1 }
	assert file > 0 && file < recipient
}

fn test_permanent_deletion_asks_for_confirmation() {
	mut state := app.new_app_state()
	state.accounts = [domain.Account{ id: 'a', incoming: domain.ServerConfig{ host: 'imap.x.fr' } }]
	state.folders = [
		domain.Folder{ id: 'a/in', account_id: 'a', folder_type: .inbox },
		domain.Folder{ id: 'a/trash', account_id: 'a', folder_type: .trash },
		domain.Folder{ id: 'b/personal', account_id: 'b', folder_type: .custom },
	]
	state.opened_email = domain.Email{ id: 'm', account_id: 'a', folder_id: 'a/in' }
	mut out := render_shell(state)
	assert out.contains('data-event="btn_delete_mail" aria-label')
	assert out.contains('data-event="move_a/trash"')
	assert !out.contains('data-event="move_a/in"')
	assert !out.contains('data-event="move_b/personal"')
	state.opened_email = domain.Email{ id: 'm', account_id: 'a', folder_id: 'a/trash' }
	out = render_shell(state)
	assert out.contains('data-event="btn_delete_mail" data-confirm="Permanently delete')
}

fn test_load_more_is_offered_only_when_useful() {
	mut state := app.new_app_state()
	state.accounts = [domain.Account{ id: 'a', incoming: domain.ServerConfig{ host: 'imap.x.fr' } }]
	state.folders = [domain.Folder{ id: 'a/in', account_id: 'a', folder_type: .inbox }]
	state.selected_folder_id = 'a/in'
	state.emails = [domain.Email{ id: 'm', account_id: 'a', folder_id: 'a/in' }]
	assert !render_shell(state).contains('btn_load_more')
	state.folders[0].has_older = true
	assert render_shell(state).contains('data-event="btn_load_more">Load older')
	state.older_folder = 'a/in'
	assert render_shell(state).contains('data-event="btn_load_more" disabled>Loading')
}

fn test_online_event_is_read_only_and_escaped() {
	mut state := hostile_state()
	state.set_view(.calendar)
	state.viewed_event = domain.Event{ id: hostile, calendar_id: 'c', title: hostile, location: hostile, description: hostile, start_time: state.month, end_time: state.month }
	state.events << state.viewed_event or { panic('') }
	out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('Read-only')
	assert !out.contains('btn_save_event')
	assert !out.contains('btn_delete_event')
}

fn test_server_search_is_offered_then_followed() {
	mut state := hostile_state()
	state.search = 'quote'
	assert render_shell(state).contains('Also search the server')
	state.server_search = .wanted
	busy := render_shell(state)
	assert busy.contains(' data-remote') && busy.contains('Searching the server…')
	state.server_search = .done
	state.server_failure = hostile
	done := render_shell(state)
	assert done.contains('Search the server again') && !done.contains(' data-remote')
	assert !done.contains('<img') && done.contains('Incomplete search')
}

fn test_search_results_name_their_folder() {
	mut state := hostile_state()
	state.emails[0].folder_id = hostile
	state.search = hostile
	out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('<span class="folder">')
	assert !out.contains('id="btn_close_search" data-event="btn_close_search" data-cancel')
	state.opened_email = none
	state.emails = []
	empty := render_shell(state)
	assert empty.contains('No results')
	assert empty.contains('id="btn_close_search" data-event="btn_close_search" data-cancel')
}

fn test_layout_frame_is_isolated() {
	mut state := hostile_state()
	mut email := state.opened_email or { panic('') }
	email.has_html = true
	state.opened_email = email
	mut out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('sandbox="allow-same-origin allow-popups"')
	assert out.contains('id="blocked_images" hidden')
	assert !out.contains('<div class="body">')
	state.remote_images = true
	assert !render_shell(state).contains('blocked_images')
	state.plain_text = true
	out = render_shell(state)
	assert !out.contains('<iframe') && out.contains('btn_layout')

	page := mail.render_message_document('<p>a</p><img src="https://x.fr/a">', false)
	assert page.blocked == 1
	assert page.html.contains('default-src \'none\'; style-src \'unsafe-inline\'; img-src data:"')
}

fn test_outlook_editors_offer_a_destination_and_freeze() {
	mut state := hostile_state()
	state.accounts[0].provider = .microsoft
	state.calendars = [domain.Calendar{ id: hostile, account_id: hostile, name: hostile, can_edit: true }]
	state.set_view(.calendar)
	state.editing_event = true
	mut out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('name="event_calendar"') && out.contains('btn_save_event')
	state.set_view(.contacts)
	state.contact_form.id = ''
	state.editing_contact = true
	out = render_shell(state)
	assert !out.contains('<img')
	assert out.contains('Incomplete refresh')
	assert out.contains('contacts_in_local') && out.contains('<option value="Home">Home</option>')
	assert !out.contains('contact_email_label_0'), 'Outlook does not keep this label'

	state.online_edit = domain.OnlineEdit{}
	out = render_shell(state)
	assert out.contains(' data-online') && out.contains(' inert')
	assert !out.contains('btn_save_contact')
	state.set_view(.calendar)
	assert !render_shell(state).contains('btn_save_event')
}

fn test_common_inbox_names_the_account_of_each_message() {
	mut state := hostile_state()
	state.accounts << domain.Account{ id: 'b', email_address: 'b@x.fr' }
	state.folders = [
		domain.Folder{ id: 'a/in', account_id: hostile, folder_type: .inbox },
		domain.Folder{ id: 'b/in', account_id: 'b', folder_type: .inbox },
	]
	state.emails = [domain.Email{ id: 'm', account_id: 'b', folder_id: 'b/in' }]
	state.selected_folder_id = 'b/in'
	assert render_shell(state).contains('id="account_all" data-event="folder_*"')
	state.selected_folder_id = app.all_inboxes_id
	out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('title="b@x.fr">x.fr</span>')
	state.accounts << domain.Account{ id: 'c', email_address: 'c@x.fr' }
	assert render_shell(state).contains('title="b@x.fr">b@x.fr</span>'), 'same domain: whole address'
	assert out.contains('Inboxes of all accounts')
	assert out.contains('id="account_all" data-event="folder_*" aria-current="true"')
}

fn test_unread_list_names_folders_and_follows_the_server() {
	mut state := hostile_state()
	state.emails[0].folder_id = hostile
	state.unread_only = true
	state.server_search = .wanted
	mut out := render_shell(state)
	assert !out.contains('<img')
	assert out.contains('<span class="folder">')
	assert out.contains('id="tab_unread" data-event="btn_unread" aria-label="All unread" aria-current="true"')
	assert out.count('aria-current="true"') == 2, 'the list and the open message, not the folder'
	assert out.contains(' data-remote') && out.contains('Searching the server…')
	assert !out.contains('All read')
	state.emails = []
	assert !render_shell(state).contains('All read'), 'the server has not answered yet'
	state.server_search = .done
	assert render_shell(state).contains('All read')
	state.server_has_more = true
	assert render_shell(state).contains('read more')
}

fn test_tour_covers_the_page() {
	mut state := hostile_state()
	assert !render_shell(state).contains('id="tour"')
	for i, step in app.tour_steps {
		state.tour_step = i
		out := render_shell(state)
		assert !out.contains('<img')
		assert out.contains('<div class="shell" inert')
		assert out.contains(step.title) && out.contains('id="tour_main"')
		assert out.contains('<button class="spot"') == step.is_click
	}
	assert render_shell(state).contains('tour_add_account')
	state.tour_has_account = true
	assert !render_shell(state).contains('tour_add_account')
}

fn test_sender_bubble_escapes_the_address() {
	mut state := hostile_state()
	state.set_view(.mail)
	state.emails = [
		domain.Email{
			id:   'm'
			from: domain.EmailAddress{hostile, '${hostile}@x.fr'}
		},
		domain.Email{
			id:   'n'
			from: domain.EmailAddress{'Zoé', 'Zoe@x.fr'}
		},
	]
	state.known_addresses = {
		'zoe@x.fr': true
	}
	out := render_shell(state)
	assert !out.contains('<img') && out.contains('data-sender="&')
	assert out.contains('data-sender="Zoe@x.fr" data-known>')
}

fn test_shell_follows_the_language() {
	defer {
		i18n.use('en')
	}
	mut state := app.new_app_state()
	state.set_view(.settings)
	assert render_shell(state).contains(' data-lang="en"')
	i18n.use('fr')
	out := render_shell(state)
	assert out.contains(' data-lang="fr"') && out.contains('>Langue<')
	texts := out.all_after(' data-texts="').all_before('"')
	assert texts.starts_with('{&') && texts.contains('Add to contacts')
}

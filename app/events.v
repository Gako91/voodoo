module app

import i18n
import domain
import storage

// handle applies an event from the interface, then reads the displayed data again.
// Any error becomes a message for the user.
pub fn (mut a App) handle(event string) {
	a.dispatch(event) or { a.state.set_error(err.msg()) }
	a.save_draft() or { a.state.set_error(err.msg()) }
	a.reload_view() or { a.state.set_error(i18n.tr('Cannot read the data: {0}', err.str())) }
}

fn (mut a App) dispatch(event string) ! {
	match event {
		'nav_mail', 'nav_calendar', 'nav_contacts', 'nav_settings' {
			a.state.set_view(ViewMode.from_string(event.all_after('nav_')) or { ViewMode.mail })
		}
		'btn_compose' { a.open_compose() }
		'btn_send_mail' { a.queue_send()! }
		'sender_changed' {} // the "From" field is already taken into account
		'btn_discard_draft' { a.discard_draft() }
		'btn_add_account' {
			a.close_account_form()
			a.state.adding_account = true
		}
		'open_account_form', 'tour_add_account' {
			a.state.set_view(.settings)
			a.close_account_form()
			a.state.adding_account = true
		}
		'sign_in_google' { a.open_sign_in(.google, domain.Account{})! }
		'sign_in_microsoft' { a.open_sign_in(.microsoft, domain.Account{})! }
		'btn_sign_in' { a.start_sign_in()! }
		'btn_cancel_account' { a.close_account_form() }
		'cal_prev' { a.shift_month(-1) }
		'cal_next' { a.shift_month(1) }
		'cal_today' { a.show_today() }
		'btn_add_event' { a.new_event('')! }
		'btn_save_event' { a.save_event()! }
		'btn_cancel_event' { a.state.editing_event = false }
		'btn_delete_event' { a.delete_event()! }
		'btn_add_contact' { a.new_contact()! }
		'btn_edit_contact' { a.edit_contact() }
		'btn_save_contact' { a.save_contact()! }
		'btn_cancel_contact' { a.state.editing_contact = false }
		'btn_delete_contact' { a.delete_contact()! }
		'btn_more_emails' { a.state.contact_form.emails << domain.ContactEmail{} }
		'btn_more_phones' {
			a.state.contact_form.phones << domain.PhoneNumber{
				label: domain.phone_mobile
			}
		}
		'btn_write_contact' { a.write_to_contact() }
		'btn_reply' { a.reply() }
		'btn_reply_all' { a.reply_all() }
		'btn_forward' { a.forward() }
		'btn_delete_mail' { a.delete_opened()! }
		'btn_close_mail' { a.state.selected_email_id = '' }
		'btn_close_search' { a.find_mail('') }
		'btn_search_server' { a.search_server() }
		'btn_plain_text' { a.state.plain_text = true }
		'btn_layout' { a.state.plain_text = false }
		'btn_images' { a.state.remote_images = true }
		'btn_unread' { a.open_unread() }
		'btn_load_more' { a.load_more() }
		'btn_close_event' { a.state.viewed_event = none }
		'notify_on' { a.set_notifies(true)! }
		'notify_off' { a.set_notifies(false)! }
		'mail_changed' { a.request_sync() }
		'tour_end' {
			// The tour may have held back a sync.
			a.request_sync()
			a.request_calendar_sync()
		}
		'btn_sync', 'auto_sync' {
			if event == 'btn_sync' {
				a.refresh_unread()
			}
			a.request_sync()
			a.request_calendar_sync()
		}
		else { a.dispatch_item(event)! }
	}
}

// dispatch_item handles the events that carry an identifier.
fn (mut a App) dispatch_item(event string) ! {
	if event.starts_with('detach_') {
		a.detach_file(event.all_after('detach_').int())
	} else if event.starts_with('download_') {
		a.request_download(event.all_after('download_').int())
	} else if event.starts_with('move_') {
		a.move_opened(event.all_after('move_'))!
	} else if event.starts_with('find_') {
		a.find_mail(event.all_after_first('find_'))
	} else if event.starts_with('mailto:') {
		a.write_to(event)
	} else if event.starts_with('show_mail_') {
		a.show_mail(event.all_after('show_mail_'))!
	} else if event.starts_with('folder_') {
		a.open_folder(event.all_after('folder_'))
	} else if event.starts_with('add_sender_') {
		a.add_sender(event.all_after('add_sender_'))!
	} else if event.starts_with('email_') {
		a.open_email(event.all_after('email_'))!
	} else if event.starts_with('edit_account_') {
		a.edit_account(event.all_after('edit_account_'))
	} else if event.starts_with('reconnect_') {
		account := a.state.account(event.all_after('reconnect_')) or { return }
		a.open_sign_in(account.provider, account)!
	} else if event.starts_with('day_') {
		a.new_event(event.all_after('day_'))!
	} else if event.starts_with('event_') {
		a.open_event(event.all_after('event_'))!
	} else if event.starts_with('contacts_in_') {
		a.choose_contacts(event.all_after('contacts_in_'))
	} else if event.starts_with('contact_') {
		a.check_contact_form()!
		a.state.selected_contact_id = event.all_after('contact_')
		a.state.editing_contact = false
	} else if event.starts_with('language_') {
		code := event.all_after('language_')
		a.state.language = if code == 'system' { '' } else { code }
		i18n.use(a.state.language)
		a.db.set_setting('language', a.state.language)!
	} else if event.starts_with('theme_') {
		name := event.all_after('theme_')
		a.state.theme = Theme.from_string(name) or { return error(i18n.tr('Unknown theme')) }
		a.db.set_setting('theme', name)!
	}
}

fn (mut a App) open_email(id string) ! {
	a.state.selected_email_id = id
	a.state.plain_text = false
	a.state.remote_images = false
	a.state.html_failed = ''
	mut mails := storage.new_mail_repository(&a.db)
	if mails.mark_read(id)! {
		if a.state.unread_only {
			a.state.kept_unread << id
		}
		if a.state.receives_mail() {
			a.state.mark_pending = true
		}
	}
}

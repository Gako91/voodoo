module calendar

import app
import i18n
import views.markup

// render_calendar_choice offers the calendar of a new event.
fn render_calendar_choice(state app.AppState) string {
	calendars := state.editable_calendars()
	if state.event_form.id != '' || calendars.len == 0 {
		return ''
	}
	mut out := '<div class="field"><label for="event_calendar">${i18n.tr('In calendar')}</label><select id="event_calendar" name="event_calendar">'
	for calendar in calendars {
		selected := if calendar.id == state.event_form.calendar_id { ' selected' } else { '' }
		account := state.account(calendar.account_id) or { continue }
		out += '<option value="${markup.esc(calendar.id)}"${selected}>${markup.esc(calendar.name)} (${markup.esc(account.email_address)})</option>'
	}
	selected := if state.event_form.calendar_id == app.local_id { ' selected' } else { '' }
	return out + '<option value="${app.local_id}"${selected}>${i18n.tr('On this computer')}</option></select></div>'
}

pub fn render_event_editor(state app.AppState) string {
	form := state.event_form
	frozen := if state.is_saving_online() { ' inert' } else { '' }
	title := if form.id == '' { i18n.tr('New event') } else { i18n.tr('Edit the event') }
	checked := if form.is_all_day { ' checked' } else { '' }
	mut out := '<div class="form scroll" id="event_editor" data-scroll${frozen}><header><h2>${title}</h2></header>'
	out += markup.field(
		name:      'event_title'
		label:     i18n.tr('Title')
		value:     form.title
		autofocus: true
	)
	if form.is_recurring {
		out += '<p class="muted">${i18n.tr('Recurring event: only this date will be changed or deleted.')}</p>'
	}
	out += render_calendar_choice(state)
	out += '<label class="check"><input type="checkbox" id="event_all_day" name="event_all_day"${checked}>${i18n.tr('All day')}</label>'
	out += '<div class="pair">' +
		markup.field(
			name:  'event_start_date'
			label: i18n.tr('Start')
			value: form.start_date
			kind:  'date'
		)
	out += markup.field(
		name:  'event_start_time'
		label: i18n.tr('Start time')
		value: form.start_time
		kind:  'time'
	) +
		'</div>'
	out += '<div class="pair">' +
		markup.field(
			name:  'event_end_date'
			label: i18n.tr('End')
			value: form.end_date
			kind:  'date'
		)
	out += markup.field(
		name:  'event_end_time'
		label: i18n.tr('End time')
		value: form.end_time
		kind:  'time'
	) +
		'</div>'
	out += markup.field(name: 'event_location', label: i18n.tr('Location'), value: form.location)
	out += markup.textarea('event_description', i18n.tr('Notes'), form.description)
	if state.is_saving_online() {
		return out + '<footer><span role="status">${i18n.tr('Saving online…')}</span></footer></div>'
	}
	out += '<footer><button class="btn primary" data-event="btn_save_event" data-submit>${i18n.tr('Save')}</button>'
	out += '<button class="btn quiet" data-event="btn_cancel_event" data-cancel>${i18n.tr('Cancel')}</button>'
	if form.id != '' {
		question := if form.is_recurring {
			i18n.tr('Delete this date of the recurring event?')
		} else {
			i18n.tr('Delete this event?')
		}
		out += '<span class="spacer"></span><button class="btn quiet danger square" data-event="btn_delete_event" data-confirm="${question}" aria-label="${i18n.tr('Delete the event')}" title="${i18n.tr('Delete')}">${markup.icon('trash')}</button>'
	}
	return out + '</footer></div>'
}

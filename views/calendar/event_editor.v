module calendar

import app
import views.markup

// render_calendar_choice propose l'agenda d'un nouvel événement.
fn render_calendar_choice(state app.AppState) string {
	calendars := state.editable_calendars()
	if state.event_form.id != '' || calendars.len == 0 {
		return ''
	}
	mut out := '<div class="field"><label for="event_calendar">Agenda</label><select id="event_calendar" name="event_calendar">'
	for calendar in calendars {
		selected := if calendar.id == state.event_form.calendar_id { ' selected' } else { '' }
		account := state.account(calendar.account_id) or { continue }
		out += '<option value="${markup.esc(calendar.id)}"${selected}>${markup.esc(calendar.name)} (${markup.esc(account.email_address)})</option>'
	}
	selected := if state.event_form.calendar_id == app.local_id { ' selected' } else { '' }
	return out + '<option value="${app.local_id}"${selected}>Sur cet ordinateur</option></select></div>'
}

pub fn render_event_editor(state app.AppState) string {
	form := state.event_form
	frozen := if state.is_saving_online() { ' inert' } else { '' }
	title := if form.id == '' { 'Nouvel événement' } else { "Modifier l'événement" }
	checked := if form.is_all_day { ' checked' } else { '' }
	mut out := '<div class="form scroll" id="event_editor" data-scroll${frozen}><header><h2>${title}</h2></header>'
	out += markup.field(name: 'event_title', label: 'Titre', value: form.title, autofocus: true)
	if form.is_recurring {
		out += '<p class="muted">Événement périodique : seule cette date sera modifiée ou supprimée.</p>'
	}
	out += render_calendar_choice(state)
	out += '<label class="check"><input type="checkbox" id="event_all_day" name="event_all_day"${checked}>Toute la journée</label>'
	out += '<div class="pair">' +
		markup.field(
			name:  'event_start_date'
			label: 'Début'
			value: form.start_date
			kind:  'date'
		)
	out += markup.field(
		name:  'event_start_time'
		label: 'Heure de début'
		value: form.start_time
		kind:  'time'
	) +
		'</div>'
	out += '<div class="pair">' +
		markup.field(name: 'event_end_date', label: 'Fin', value: form.end_date, kind: 'date')
	out += markup.field(
		name:  'event_end_time'
		label: 'Heure de fin'
		value: form.end_time
		kind:  'time'
	) +
		'</div>'
	out += markup.field(name: 'event_location', label: 'Lieu', value: form.location)
	out += markup.textarea('event_description', 'Notes', form.description)
	if state.is_saving_online() {
		return out + '<footer><span role="status">Enregistrement chez Outlook…</span></footer></div>'
	}
	out += '<footer><button class="btn primary" data-event="btn_save_event" data-submit>Enregistrer</button>'
	out += '<button class="btn quiet" data-event="btn_cancel_event" data-cancel>Annuler</button>'
	if form.id != '' {
		question := if form.is_recurring {
			'Supprimer cette date de l’événement périodique ?'
		} else {
			'Supprimer cet événement ?'
		}
		out += '<span class="spacer"></span><button class="btn quiet danger square" data-event="btn_delete_event" data-confirm="${question}" aria-label="Supprimer l\'événement" title="Supprimer">${markup.icon('trash')}</button>'
	}
	return out + '</footer></div>'
}

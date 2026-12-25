module calendar

import domain
import views.markup

pub fn render_event_editor(form domain.EventForm) string {
	title := if form.id == '' { 'Nouvel événement' } else { "Modifier l'événement" }
	checked := if form.is_all_day { ' checked' } else { '' }
	mut out := '<div class="form scroll" id="event_editor" data-scroll><header><h2>${title}</h2></header>'
	out += markup.field(name: 'event_title', label: 'Titre', value: form.title, autofocus: true)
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
	out += '<footer><button class="btn primary" data-event="btn_save_event" data-submit>Enregistrer</button>'
	out += '<button class="btn quiet" data-event="btn_cancel_event" data-cancel>Annuler</button>'
	if form.id != '' {
		out += '<span class="spacer"></span><button class="btn quiet danger square" data-event="btn_delete_event" data-confirm="Supprimer cet événement ?" aria-label="Supprimer l\'événement" title="Supprimer">${markup.icon('trash')}</button>'
	}
	return out + '</footer></div>'
}

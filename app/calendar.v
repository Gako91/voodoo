module app

import domain
import rand
import storage
import time

fn (mut a App) shift_month(delta int) {
	index := a.state.month.year * 12 + a.state.month.month - 1 + delta
	a.state.month = time.new(year: index / 12, month: index % 12 + 1, day: 1)
}

fn (mut a App) show_today() {
	a.state.month = time.now()
}

// new_event ouvre un formulaire vide pour `date` (AAAA-MM-JJ), ou aujourd'hui.
fn (mut a App) new_event(date string) ! {
	if a.state.editing_event && a.state.event_form.id == '' && date != '' {
		// Un événement en cours de création change simplement de jour.
		a.state.event_form.start_date = date
		a.state.event_form.end_date = date
		return
	}
	a.check_event_form()!
	day := if date == '' { time.now().ymmdd() } else { date }
	a.state.event_form = domain.EventForm{
		start_date: day
		end_date:   day
	}
	a.state.event_form_start = a.state.event_form
	a.state.editing_event = true
	a.state.viewed_event = none
}

// check_event_form refuse d'abandonner une saisie sans décision explicite.
fn (a &App) check_event_form() ! {
	if a.state.editing_event && a.state.event_form != a.state.event_form_start {
		return error("Enregistrez ou annulez d'abord l'événement en cours")
	}
}

// open_event ouvre un événement : modifiable s'il est local, sinon en lecture.
fn (mut a App) open_event(id string) ! {
	a.check_event_form()!
	mut repo := storage.new_calendar_repository(&a.db)
	event := repo.get_event(id)!
	a.state.editing_event = event.calendar_id == local_id
	if !a.state.editing_event {
		a.state.viewed_event = event
		return
	}
	a.state.viewed_event = none
	a.state.event_form = domain.new_event_form(event)
	a.state.event_form_start = a.state.event_form
}

fn (mut a App) save_event() ! {
	form := a.state.event_form
	mut repo := storage.new_calendar_repository(&a.db)
	base := if form.id == '' {
		id := rand.uuid_v4()
		domain.Event{
			id:          id
			uid:         id
			calendar_id: local_id
			status:      .confirmed
			created_at:  time.now()
		}
	} else {
		repo.get_event(form.id)!
	}
	event := form.apply(base)!
	repo.save_event(event)!
	a.state.editing_event = false
	a.state.month = event.start_time
	a.state.set_success('Événement enregistré')
}

fn (mut a App) delete_event() ! {
	mut repo := storage.new_calendar_repository(&a.db)
	repo.delete_event(a.state.event_form.id)!
	a.state.editing_event = false
	a.state.set_success('Événement supprimé')
}

module app

import i18n

const tour_setting = 'tour'

// TourStep is a step of the guided tour. Its texts are translated on display.
pub struct TourStep {
pub:
	title    string
	text     string
	target   string   // selector of the highlighted area, or empty
	is_click bool     // clicking this area leads to the next step
	screen   []string // events that bring up the screen to show, wherever we come from
}

pub const tour_steps = [
	TourStep{
		title:  i18n.mark('Welcome to Voodoo')
		text:   i18n.mark('This tour shows the essentials in a few steps. The messages shown are made up: nothing is sent, and your data is not touched.')
		screen: ['folder_inbox']
	},
	TourStep{
		title:    i18n.mark('Reading a message')
		text:     i18n.mark('A dot marks unread messages. Click this one to open it.')
		target:   '#email_demo-0'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  i18n.mark('Replying, forwarding')
		text:   i18n.mark('The actions are above the message. On the keyboard: R to reply, A to reply to all, F to forward.')
		target: '.reader > header'
		screen: ['folder_inbox', 'email_demo-0']
	},
	TourStep{
		title:    i18n.mark('Your folders')
		text:     i18n.mark('Each icon is a folder; its name appears on hover. This one gathers all the unread messages of the account: click it.')
		target:   '#tab_unread'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  i18n.mark('Finding a message')
		text:   i18n.mark('Only the unread messages remain. Type / then a word to filter a list, and Enter to search all folders.')
		target: '.mail .filter'
		screen: ['btn_unread']
	},
	TourStep{
		title:    i18n.mark('Writing')
		text:     i18n.mark('This button, or the N key, opens a new message. Click it.')
		target:   '#btn_compose'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  i18n.mark('A draft is always kept')
		text:   i18n.mark('You can close it and come back later: your text is saved as you type. Ctrl + Enter sends the message.')
		target: '.compose .bar'
		screen: ['btn_compose']
	},
	TourStep{
		title:    i18n.mark('The calendar')
		text:     i18n.mark('Your calendars have their own page. Click to open it.')
		target:   '#nav_calendar'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:    i18n.mark('The contacts')
		text:     i18n.mark('Here are the current month and the upcoming events. Now move on to the contacts.')
		target:   '#nav_contacts'
		is_click: true
		screen:   ['nav_calendar']
	},
	TourStep{
		title:  i18n.mark('Over to you')
		text:   i18n.mark('Accounts, theme and all the shortcuts are in the settings. You can restart this tour from there.')
		target: '#nav_settings'
		screen: ['nav_contacts']
	},
]

// Tour is a tour in progress. It has its own application, in memory: the user's
// accounts, mail and draft are left alone.
pub struct Tour {
pub mut:
	app     App
	is_open bool
}

// wants_tour: the tour opens by itself only once, and only without any account.
pub fn (mut a App) wants_tour() bool {
	seen := a.db.get_setting(tour_setting) or { return false }
	return seen == '' && a.state.accounts.len == 0
}

// start_tour opens the tour at its first step.
pub fn (mut a App) start_tour() !Tour {
	a.db.set_setting(tour_setting, 'seen')!
	mut tour := Tour{
		app:     new_application(':memory:')!
		is_open: true
	}
	tour.app.load_demo() or {
		tour.close()
		return err
	}
	tour.app.state.theme = a.state.theme
	tour.app.state.language = a.state.language
	tour.app.state.tour_has_account = a.state.accounts.len > 0
	tour.show(0)
	return tour
}

// handle only obeys the buttons of the tour. Their event carries the number of the
// step wanted: a double click skips none.
pub fn (mut t Tour) handle(event string) {
	if event.starts_with('tour_step_') {
		t.show(event.all_after('tour_step_').int())
	}
}

fn (mut t Tour) show(step int) {
	if step < 0 || step >= tour_steps.len {
		return
	}
	for event in tour_steps[step].screen {
		t.app.handle(event)
	}
	t.app.state.tour_step = step
}

pub fn (mut t Tour) close() {
	if t.is_open {
		t.is_open = false
		t.app.close()
	}
}

module app

const tour_setting = 'tour'

// TourStep est une étape de la visite guidée.
pub struct TourStep {
pub:
	title    string
	text     string
	target   string   // sélecteur de la zone montrée, ou vide
	is_click bool     // cliquer sur cette zone mène à l'étape suivante
	screen   []string // événements qui amènent l'écran à montrer, d'où qu'on vienne
}

pub const tour_steps = [
	TourStep{
		title:  'Bienvenue dans Voodoo'
		text:   'Cette visite montre l’essentiel en quelques étapes. Les messages affichés sont fictifs : rien n’est envoyé, et vos données ne sont pas touchées.'
		screen: ['folder_inbox']
	},
	TourStep{
		title:    'Lire un message'
		text:     'Un point signale les messages non lus. Cliquez sur celui-ci pour l’ouvrir.'
		target:   '#email_demo-0'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  'Répondre, transférer'
		text:   'Les actions sont au-dessus du message. Au clavier : R pour répondre, A pour répondre à tous, F pour transférer.'
		target: '.reader > header'
		screen: ['folder_inbox', 'email_demo-0']
	},
	TourStep{
		title:    'Vos dossiers'
		text:     'Chaque icône est un dossier ; son nom apparaît au survol. Celle-ci réunit tous les messages non lus du compte : cliquez dessus.'
		target:   '#tab_unread'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  'Retrouver un message'
		text:   'Il ne reste que les non lus. Tapez / puis un mot pour filtrer une liste, et Entrée pour chercher dans tous les dossiers.'
		target: '.mail .filter'
		screen: ['btn_unread']
	},
	TourStep{
		title:    'Écrire'
		text:     'Ce bouton, ou la touche N, ouvre un nouveau message. Cliquez dessus.'
		target:   '#btn_compose'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:  'Un brouillon toujours gardé'
		text:   'Vous pouvez fermer et reprendre plus tard : votre texte est enregistré à mesure. Ctrl + Entrée envoie le message.'
		target: '.compose .bar'
		screen: ['btn_compose']
	},
	TourStep{
		title:    'Le calendrier'
		text:     'Vos agendas ont leur page. Cliquez pour l’ouvrir.'
		target:   '#nav_calendar'
		is_click: true
		screen:   ['folder_inbox']
	},
	TourStep{
		title:    'Les contacts'
		text:     'Voici le mois en cours et les prochains rendez-vous. Passez maintenant aux contacts.'
		target:   '#nav_contacts'
		is_click: true
		screen:   ['nav_calendar']
	},
	TourStep{
		title:  'À vous'
		text:   'Les comptes, le thème et tous les raccourcis sont dans les paramètres. Vous pourrez y relancer cette visite.'
		target: '#nav_settings'
		screen: ['nav_contacts']
	},
]

// Tour est une visite en cours. Elle a sa propre application, en mémoire : les
// comptes, le courrier et le brouillon de l'utilisateur restent à l'écart.
pub struct Tour {
pub mut:
	app     App
	is_open bool
}

// wants_tour : la visite ne s'ouvre d'elle-même qu'une fois, sans aucun compte.
pub fn (mut a App) wants_tour() bool {
	seen := a.db.get_setting(tour_setting) or { return false }
	return seen == '' && a.state.accounts.len == 0
}

// start_tour ouvre la visite à sa première étape.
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
	tour.app.state.tour_has_account = a.state.accounts.len > 0
	tour.show(0)
	return tour
}

// handle n'obéit qu'aux boutons de la visite. Leur événement porte le numéro de
// l'étape voulue : un double clic n'en saute aucune.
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

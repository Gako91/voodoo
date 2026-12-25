module main

import sync
import vulpi.capabilities
import vulpi.ipc
import vulpi.webview
import app
import views

const window_width = 1000
const window_height = 700
const window_name = 'main'
const app_origin = 'vulpi://app'

@[heap]
pub struct VoodooUI {
pub mut:
	app app.App
mut:
	// Les gestionnaires IPC peuvent s'exécuter hors du thread principal.
	mu &sync.Mutex = sync.new_mutex()
}

// render renvoie le HTML correspondant à l'état courant.
fn (mut ui VoodooUI) render() string {
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	return views.render_shell(ui.app.state)
}

// on_event applique un événement d'interface puis renvoie le nouveau rendu.
fn (mut ui VoodooUI) on_event(event string) string {
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	ui.handle_ui_event(event)
	return views.render_shell(ui.app.state)
}

fn (mut ui VoodooUI) handle_ui_event(event string) {
	match event {
		'nav_mail' {
			app.execute_command(mut ui.app, app.Command{ kind: .change_view, payload: 'mail' }) or {}
		}
		'nav_calendar' {
			app.execute_command(mut ui.app, app.Command{ kind: .change_view, payload: 'calendar' }) or {}
		}
		'nav_contacts' {
			app.execute_command(mut ui.app, app.Command{ kind: .change_view, payload: 'contacts' }) or {}
		}
		'nav_settings' {
			app.execute_command(mut ui.app, app.Command{ kind: .change_view, payload: 'settings' }) or {}
		}
		'btn_compose' {
			ui.app.state.set_status("Rédaction d'un nouveau message...")
		}
		else {
			if event.starts_with('folder_') {
				folder_id := event.all_after('folder_')
				ui.app.state.selected_folder_id = folder_id
				ui.app.state.set_status('Dossier sélectionné : ${folder_id}')
			} else if event.starts_with('email_') {
				email_id := event.all_after('email_')
				ui.app.state.selected_email_id = email_id
				ui.app.state.set_status('E-mail sélectionné : ${email_id}')
			}
		}
	}
}

fn main() {
	println('Lancement de Voodoo Email Client (Vulpi)...')
	mut application := app.new_application('voodoo.db') or {
		panic("Erreur d'initialisation de la base de données: ${err}")
	}
	defer {
		application.close()
	}

	mut ui := &VoodooUI{
		app: application
	}

	run_window(mut ui) or {
		eprintln("Erreur d'interface Vulpi: ${err}")
	}
}

fn run_window(mut ui VoodooUI) ! {
	webview.register_protocol_text_asset('index.html', views.index_html, 'text/html')!
	webview.register_protocol_text_asset('style.css', views.style_css, 'text/css')!
	webview.register_protocol_text_asset('app.js', views.app_js, 'text/javascript')!

	mut router := ipc.new_router()
	router.register('ui.render', fn [mut ui] (_ ipc.Message) !string {
		return ui.render()
	})
	router.register('ui.event', fn [mut ui] (msg ipc.Message) !string {
		return ui.on_event(msg.payload)
	})

	// Vulpi refuse tout par défaut : seules ces deux commandes sont ouvertes.
	mut perms := capabilities.new_permission_set()
	for command in ['ui.render', 'ui.event'] {
		perms.grant(capabilities.Capability{
			window:  window_name
			command: command
			scopes:  [app_origin]
		})
	}

	mut view := webview.create(
		title:  'Voodoo — Client Email & Calendrier'
		url:    '${app_origin}/index.html'
		width:  window_width
		height: window_height
		app_id: 'voodoo'
	)!
	webview.attach_view_bridge(mut view, mut router, perms, window_name, app_origin)!
	webview.run_view(view)!
}

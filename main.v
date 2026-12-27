module main

import json2
import os
import rand
import sync
import time
import vulpi.capabilities
import vulpi.ipc
import vulpi.plugins.opener
import vulpi.webview
import app
import domain
import protocols.oauth
import security
import services
import storage
import views
import views.mail

const window_width = 1240
const window_height = 800
const min_window_width = 960
const min_window_height = 600
const window_name = 'main'
const app_origin = 'vulpi://app'
// Les images distantes ne sont chargées que dans le cadre d'un message, dont la
// propre politique les interdit tant qu'elles ne sont pas demandées.
const content_policy = webview.default_csp_header.replace('img-src ', 'img-src https: ')
// Envoi, réception, recherche, agendas, leur modification, marquage, déplacement, mise en page,
// téléchargement, choix d'un fichier et connexion d'un compte occupent chacun un
// thread au plus ; les autres gardent l'interface réactive.
const ipc_workers = 13
const ipc_queue_size = 64

@[heap]
pub struct VoodooUI {
pub mut:
	app app.App
mut:
	tour        app.Tour
	credentials security.CredentialStore = security.SystemCredentials{}
	access      &services.Access         = services.new_access(security.SystemCredentials{})
	// Dossier où le sélecteur de fichiers s'ouvre.
	attach_dir string = os.home_dir()
	// Prévient des nouveaux messages, une fois la fenêtre ouverte.
	watch ?&services.MailWatch
	view  ?webview.WebView
	// Les gestionnaires IPC peuvent s'exécuter hors du thread principal.
	mu &sync.Mutex = sync.new_mutex()
}

// UiEvent est un clic, accompagné des champs présents dans la page.
struct UiEvent {
	event    string
	fields   map[string]string
	password string
}

// on_event applique un événement d'interface puis renvoie le nouveau rendu.
fn (mut ui VoodooUI) on_event(payload string) !string {
	ev := json2.decode[UiEvent](payload)!
	ui.mu.lock()
	was_touring := ui.tour.is_open
	if html := ui.tour_page(ev.event) {
		ui.mu.unlock()
		return html
	}
	// Les champs de la visite ne sont pas ceux de l'utilisateur.
	if !was_touring {
		ui.app.apply_fields(ev.fields)
	}
	ui.mu.unlock()

	// Le trousseau peut attendre un déverrouillage : jamais sous le verrou.
	if ev.event == 'btn_save_account' {
		ui.save_account(ev.password)
	} else if ev.event == 'btn_sign_in' && ev.password != '' {
		ui.save_client_secret(ev.password)
	} else if ev.event.starts_with('delete_account_') {
		ui.delete_account(ev.event.all_after('delete_account_'))
	}

	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	ui.app.handle(ev.event)
	html := views.render_shell(ui.app.state)
	// Un message n'est affiché qu'une fois.
	ui.app.state.set_status('')
	return html
}

// tour_page renvoie la visite guidée si elle est ouverte ou s'ouvre, sinon none.
// Les événements qui la ferment sont ensuite traités par l'application.
fn (mut ui VoodooUI) tour_page(event string) ?string {
	if ui.tour.is_open {
		if event in ['tour_end', 'tour_add_account'] || event.starts_with('show_mail_')
			|| event.starts_with('mailto:') {
			ui.tour.close()
			return none
		}
		ui.tour.handle(event)
	} else if event == 'btn_tour' || (event == 'auto_sync' && ui.app.wants_tour()) {
		ui.tour = ui.app.start_tour() or {
			ui.app.state.set_error('Visite guidée indisponible : ${err}')
			return none
		}
	} else {
		return none
	}
	return views.render_shell(ui.tour.app.state)
}

// save_draft enregistre la saisie en cours, sans nouveau rendu.
fn (mut ui VoodooUI) save_draft(payload string) ! {
	ev := json2.decode[UiEvent](payload)!
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	if ui.tour.is_open {
		return
	}
	ui.app.apply_fields(ev.fields)
	ui.app.save_draft()!
}

// recipients donne à la page les adresses des contacts, en JSON.
fn (mut ui VoodooUI) recipients() !string {
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	return json2.encode(ui.app.recipients()!)
}

fn (mut ui VoodooUI) set_error(message string) {
	ui.mu.lock()
	ui.app.state.set_error(message)
	ui.mu.unlock()
}

fn (mut ui VoodooUI) save_account(password string) {
	ui.mu.lock()
	form := ui.app.state.account_form
	existing := ui.app.state.account(form.id)
	ui.mu.unlock()
	base := existing or {
		domain.Account{
			id:         rand.uuid_v4()
			created_at: time.now()
		}
	}
	account := form.apply(base) or {
		ui.set_error(err.msg())
		return
	}
	is_new := existing == none
	if password == '' && is_new {
		ui.set_error('Indiquez le mot de passe')
		return
	}
	key := security.account_key(account.id)
	// Nouveau compte : le mot de passe est rangé avant l'écriture en base.
	// Compte existant : la base est d'abord mise à jour pour ne pas écraser
	// l'ancien mot de passe si l'enregistrement échoue.
	if is_new && password != '' {
		ui.credentials.set(key, password) or {
			ui.set_error('Trousseau indisponible : ${err}')
			return
		}
	}
	ui.mu.lock()
	mut failure := ''
	ui.app.save_account(account) or { failure = reason(err) }
	ui.mu.unlock()
	if failure != '' {
		if is_new {
			ui.credentials.delete(key) or {}
		}
		ui.set_error('Compte non enregistré : ${failure}')
		return
	}
	defer {
		ui.restart_watch()
	}
	// En modification, un champ vide garde le mot de passe actuel.
	if !is_new && password != '' {
		ui.credentials.set(key, password) or {
			ui.set_error('Compte enregistré, mais mot de passe inchangé au trousseau : ${err}')
		}
	}
}

fn (mut ui VoodooUI) delete_account(id string) {
	ui.mu.lock()
	mut failure := ''
	ui.app.remove_account(id) or { failure = reason(err) }
	ui.mu.unlock()
	if failure != '' {
		ui.set_error('Compte non supprimé : ${failure}')
		return
	}
	ui.access.forget(id)
	ui.restart_watch()
	ui.credentials.delete(security.account_key(id)) or {
		ui.set_error('Compte supprimé, mais ses identifiants restent au trousseau : ${err}')
	}
}

// save_client_secret range le code secret de Voodoo chez le fournisseur choisi.
fn (mut ui VoodooUI) save_client_secret(secret string) {
	ui.mu.lock()
	sign_in := ui.app.state.sign_in
	ui.mu.unlock()
	provider := (sign_in or { return }).provider
	ui.credentials.set(security.client_key(provider.str()), secret.trim_space()) or {
		ui.set_error('Trousseau indisponible : ${err}')
	}
}

// sign_in connecte un compte par le navigateur, sans bloquer l'interface.
fn (mut ui VoodooUI) sign_in() {
	ui.mu.lock()
	job := ui.app.take_sign_in() or {
		ui.mu.unlock()
		return
	}
	ui.mu.unlock()

	mut failure := ''
	ui.connect_account(job) or { failure = reason(err) }

	ui.mu.lock()
	ui.app.finish_sign_in(job.number, failure)
	ui.mu.unlock()
}

fn (mut ui VoodooUI) expects_sign_in(number int) bool {
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	return ui.app.state.expects_sign_in(number)
}

fn (mut ui VoodooUI) connect_account(job app.SignInJob) ! {
	provider := oauth.provider(job.provider)!
	client_secret := if provider.needs_secret {
		ui.credentials.get(security.client_key(job.provider.str())) or {
			return error('indiquez le code secret du client')
		}
	} else {
		''
	}
	session := provider.sign_in(
		client_id:     job.client_id
		client_secret: client_secret
		login_hint:    job.login_hint
		open:          open_in_browser
		stopped:       fn [mut ui, job] () bool {
			return !ui.expects_sign_in(job.number)
		}
	)!

	ui.mu.lock()
	existing := ui.app.state.signed_in_account(job, session.email, session.username) or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	base := if existing.id != '' {
		existing
	} else {
		domain.Account{
			id:         rand.uuid_v4()
			created_at: time.now()
		}
	}
	account := domain.Account{
		...oauth.configure(base, job.provider, session)
		updated_at: time.now()
	}
	// L'autorisation est rangée d'abord ; un échec ensuite rend l'ancien secret.
	key := security.account_key(account.id)
	previous := ui.credentials.get(key) or { '' }
	ui.credentials.set(key, session.grant.encode())!
	ui.mu.lock()
	mut failure := ''
	if ui.app.state.expects_sign_in(job.number) {
		ui.app.save_account(account) or { failure = reason(err) }
	} else {
		failure = 'connexion annulée'
	}
	ui.mu.unlock()
	if failure != '' {
		if previous == '' {
			ui.credentials.delete(key) or {}
		} else {
			ui.credentials.set(key, previous)!
		}
		return error(failure)
	}
	ui.access.keep_session(account.id, session)
	ui.restart_watch()
}

// reason décrit une erreur ; un texte vide passerait pour une réussite.
fn reason(err IError) string {
	return services.describe(err)
}

// send_pending_mail envoie le message en attente, sans bloquer l'interface.
fn (mut ui VoodooUI) send_pending_mail() {
	ui.mu.lock()
	job := ui.app.take_send_job() or {
		ui.mu.unlock()
		return
	}
	ui.mu.unlock()

	mut failure := ''
	sent := services.send_draft(job.account, job.draft, job.files, mut ui.access) or {
		failure = reason(err)
		services.SentMail{}
	}

	// Le brouillon est effacé avant la copie : un message parti ne doit pas
	// pouvoir être renvoyé, même si la suite échoue.
	ui.mu.lock()
	ui.app.finish_send(failure)
	ui.mu.unlock()
	if failure != '' {
		return
	}

	services.save_sent_copy(job.account, sent, mut ui.access) or { failure = reason(err) }

	ui.mu.lock()
	ui.app.finish_copy(job.account.id, failure)
	ui.mu.unlock()
}

// sync_mail lit le courrier des comptes, sans bloquer l'interface.
fn (mut ui VoodooUI) sync_mail() ! {
	ui.mu.lock()
	requests := ui.app.take_sync_requests() or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	if requests.len == 0 {
		return
	}

	mut snapshots := []domain.AccountSnapshot{}
	mut errors := []string{}
	mut answered := []domain.Account{}
	for request in requests {
		snapshots << services.receive_mail(request, mut ui.access) or {
			errors << '${request.account.email_address} : ${reason(err)}'
			continue
		}
		answered << request.account
	}

	ui.mu.lock()
	ui.app.finish_sync(snapshots, errors)
	notice := ui.app.take_notice()
	// Un compte modifié entre-temps attend sa prochaine réception.
	current := ui.app.state.accounts.clone()
	if mut watch := ui.watch {
		for account in answered {
			if account in current {
				watch.follow(account)
			}
		}
	}
	ui.mu.unlock()
	if message := notice {
		show_notice(message)
	}
}

// show_notice annonce les messages arrivés dans les notifications du système.
fn show_notice(notice app.MailNotice) {
	webview.dispatch_main(fn [notice] () {
		mut ticket := webview.show_notification(webview.NotificationOptions{
			title:        notice.title
			body:         notice.body
			// Rendu au clic ; Vulpi limite sa longueur.
			id:           if notice.email_id.len > 255 { '' } else { notice.email_id }
			group:        'courrier'
			action_label: 'Ouvrir'
		}) or {
			eprintln('Notification impossible : ${err}')
			return
		}
		ticket.close()
	}) or { eprintln('Notification impossible : ${err}') }
}

// connect_view relie à la page les annonces qui ne viennent pas d'elle.
fn (mut ui VoodooUI) connect_view(view webview.WebView) {
	ui.view = view
	webview.set_notification_app_name('Voodoo')
	webview.set_notification_focus_window(webview.native_window_handle(view))
	webview.on_notification_activated(fn [view] (ev webview.NotificationActivatedEvent) {
		if !ev.already_focused {
			webview.focus_view(view) or {}
		}
		webview.emit_event(view, 'mail:open', json2.encode(ev.id)) or {}
	})
	ui.watch = services.new_mail_watch(ui.access, fn [view] () {
		webview.dispatch_main(fn [view] () {
			webview.emit_event(view, 'mail:changed', 'null') or {}
		}) or {}
	})
}

// restart_watch suit les comptes tels qu'ils sont désormais.
fn (mut ui VoodooUI) restart_watch() {
	if mut watch := ui.watch {
		watch.reset()
	}
}

// sync_calendars lit les agendas et les contacts en ligne, sans bloquer l'interface.
fn (mut ui VoodooUI) sync_calendars() ! {
	ui.mu.lock()
	requests := ui.app.take_calendar_requests() or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	if requests.len == 0 {
		return
	}

	mut snapshots := []domain.CalendarSnapshot{}
	mut books := []domain.BooksSnapshot{}
	mut errors := []string{}
	for request in requests {
		email := request.account.email_address
		if request.account.caldav_url != '' {
			if found := services.receive_calendars(request, mut ui.access, mut errors) {
				snapshots << found
			} else {
				errors << '${email} : ${reason(err)}'
			}
		}
		if request.account.carddav_url != '' {
			if found := services.receive_address_books(request, mut ui.access, mut errors) {
				books << found
			} else {
				errors << '${email}, contacts : ${reason(err)}'
			}
		}
	}

	ui.mu.lock()
	ui.app.finish_calendar_sync(snapshots, books, errors)
	ui.mu.unlock()
}

// save_online envoie une modification au serveur, sans bloquer l'interface.
fn (mut ui VoodooUI) save_online() {
	ui.mu.lock()
	edit := ui.app.take_online_edit() or {
		ui.mu.unlock()
		return
	}
	ui.mu.unlock()

	mut failure := ''
	result := services.save_online(edit, mut ui.access) or {
		failure = reason(err)
		domain.OnlineResult{}
	}

	ui.mu.lock()
	ui.app.finish_online_edit(result, failure)
	ui.mu.unlock()
}

// search_mail cherche sur les serveurs, sans bloquer l'interface.
fn (mut ui VoodooUI) search_mail() ! {
	ui.mu.lock()
	job := ui.app.take_search() or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	if job.requests.len == 0 {
		return
	}

	stopped := fn [mut ui, job] () bool {
		ui.mu.lock()
		defer {
			ui.mu.unlock()
		}
		return !ui.app.state.expects_search(job.number)
	}
	mut results := []domain.FoundMail{}
	mut errors := []string{}
	for request in job.requests {
		if stopped() {
			break
		}
		results << services.search_mail(request, mut ui.access, stopped) or {
			errors << '${request.account.email_address} : ${reason(err)}'
			continue
		}
	}

	ui.mu.lock()
	ui.app.finish_search(job.number, results, errors)
	ui.mu.unlock()
}

// mark_read signale au serveur les messages lus, sans bloquer l'interface.
fn (mut ui VoodooUI) mark_read() ! {
	ui.mu.lock()
	requests := ui.app.take_marks() or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	if requests.len == 0 {
		return
	}

	mut sent := []domain.ReadMarks{}
	mut errors := []string{}
	for request in requests {
		sent << services.mark_read(request, mut ui.access, mut errors) or {
			errors << '${request.account.email_address} : ${reason(err)}'
			continue
		}
	}

	ui.mu.lock()
	ui.app.finish_marks(sent, errors)
	ui.mu.unlock()
}

// move_mail déplace ou supprime les messages en attente, sans bloquer l'interface.
fn (mut ui VoodooUI) move_mail() {
	ui.mu.lock()
	requests := ui.app.take_moves()
	ui.mu.unlock()
	if requests.len == 0 {
		return
	}

	mut by_account := map[string][]domain.MoveRequest{}
	for request in requests {
		by_account[request.account.id] << request
	}
	mut done := []string{}
	mut errors := []string{}
	for _, group in by_account {
		account := group[0].account
		done << services.move_mail(account, group, mut ui.access, mut errors) or {
			errors << '${account.email_address} : ${reason(err)}'
			continue
		}
	}

	ui.mu.lock()
	ui.app.finish_moves(done, errors)
	ui.mu.unlock()
}

// download_next télécharge la pièce jointe en tête de file.
fn (mut ui VoodooUI) download_next() {
	ui.mu.lock()
	request := ui.app.take_download() or {
		ui.mu.unlock()
		return
	}
	ui.mu.unlock()

	mut failure := ''
	path := services.download_attachment(request, mut ui.access, storage.downloads_dir()) or {
		failure = reason(err)
		''
	}

	ui.mu.lock()
	ui.app.finish_download(path, failure)
	ui.mu.unlock()
}

// read_html lit la mise en page du message ouvert, sans bloquer l'interface.
fn (mut ui VoodooUI) read_html() {
	ui.mu.lock()
	request := ui.app.take_html() or {
		ui.mu.unlock()
		return
	}
	ui.mu.unlock()

	mut failure := ''
	html := services.read_html(request, mut ui.access) or {
		failure = reason(err)
		''
	}

	ui.mu.lock()
	ui.app.finish_html(request.email_id, html, failure)
	ui.mu.unlock()
}

// message_layout renvoie la page nettoyée du message ouvert.
fn (mut ui VoodooUI) message_layout(id string) !string {
	ui.mu.lock()
	html, remote_images := ui.app.opened_html(id) or {
		ui.mu.unlock()
		return err
	}
	ui.mu.unlock()
	return json2.encode(mail.render_message_document(html, remote_images))
}

// open_link confie un lien cliqué dans un message au navigateur du système.
fn (mut ui VoodooUI) open_link(url string) {
	view := ui.view or { return }
	if url.to_lower().starts_with('mailto:') {
		webview.emit_event(view, 'mail:write', json2.encode(url)) or {}
		return
	}
	open_in_browser(url) or { ui.set_error('Lien non ouvert : ${err}') }
}

fn open_in_browser(url string) ! {
	browser := opener.new_opener(
		policy: capabilities.OpenerPolicy{
			allowed_url_schemes: ['http', 'https']
		}
	)
	browser.open_url(url, '')!
}

struct PickedFiles {
	paths   []string
	failure string
}

// attach_files ouvre le sélecteur du système et joint les fichiers choisis.
fn (mut ui VoodooUI) attach_files() ! {
	ui.mu.lock()
	start_dir := ui.attach_dir
	ui.mu.unlock()
	picked := chan PickedFiles{cap: 1}
	// GTK n'accepte d'ouvrir une fenêtre que depuis le thread principal.
	webview.pick_path_async(webview.DialogOptions{
		kind:         .open_file
		title:        'Joindre des fichiers'
		default_path: start_dir
		multiple:     true
	}, fn [picked] (result webview.DialogResult, failure string) {
		picked <- PickedFiles{
			paths:   if result.cancelled { []string{} } else { result.paths.clone() }
			failure: failure
		}
	})!
	files := <-picked
	if files.failure != '' {
		return error(files.failure)
	}
	ui.mu.lock()
	defer {
		ui.mu.unlock()
	}
	if files.paths.len > 0 {
		ui.attach_dir = os.dir(files.paths[0])
	}
	ui.app.attach_files(files.paths) or { ui.app.state.set_error(err.msg()) }
}

fn main() {
	println('Lancement de Voodoo Email Client (Vulpi)...')
	// `voodoo --demo` montre l'interface avec des données fictives, en mémoire.
	demo := '--demo' in os.args
	// Sans la base existante, démarrer à vide ferait croire que tout est perdu.
	path := if demo {
		':memory:'
	} else {
		storage.user_database_path() or {
			eprintln("Voodoo n'a pas démarré : ${err}")
			exit(1)
		}
	}
	mut application := app.new_application(path) or {
		eprintln("Voodoo n'a pas démarré, base ${path} : ${err}")
		exit(1)
	}
	defer {
		application.close()
	}

	if demo {
		application.load_demo() or { eprintln('Données de démonstration : ${err}') }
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
	router.register('ui.event', fn [mut ui] (msg ipc.Message) !string {
		return ui.on_event(msg.payload)!
	})
	router.register('draft.save', fn [mut ui] (msg ipc.Message) !string {
		ui.save_draft(msg.payload)!
		return ''
	})
	router.register('contacts.addresses', fn [mut ui] (_ ipc.Message) !string {
		return ui.recipients()!
	})
	router.register('mail.send', fn [mut ui] (_ ipc.Message) !string {
		ui.send_pending_mail()
		return ''
	})

	router.register('mail.sync', fn [mut ui] (_ ipc.Message) !string {
		ui.sync_mail()!
		return ''
	})

	router.register('mail.search', fn [mut ui] (_ ipc.Message) !string {
		ui.search_mail()!
		return ''
	})

	router.register('calendar.sync', fn [mut ui] (_ ipc.Message) !string {
		ui.sync_calendars()!
		return ''
	})

	router.register('calendar.save', fn [mut ui] (_ ipc.Message) !string {
		ui.save_online()
		return ''
	})

	router.register('mail.mark_read', fn [mut ui] (_ ipc.Message) !string {
		ui.mark_read()!
		return ''
	})

	router.register('mail.move', fn [mut ui] (_ ipc.Message) !string {
		ui.move_mail()
		return ''
	})

	router.register('mail.download', fn [mut ui] (_ ipc.Message) !string {
		ui.download_next()
		return ''
	})

	router.register('mail.html', fn [mut ui] (_ ipc.Message) !string {
		ui.read_html()
		return ''
	})

	router.register('mail.layout', fn [mut ui] (msg ipc.Message) !string {
		return ui.message_layout(msg.payload)!
	})

	router.register('account.sign_in', fn [mut ui] (_ ipc.Message) !string {
		ui.sign_in()
		return ''
	})

	router.register('mail.attach', fn [mut ui] (_ ipc.Message) !string {
		ui.attach_files()!
		return ''
	})

	// Vulpi refuse tout par défaut : seules ces commandes sont ouvertes.
	mut perms := capabilities.new_permission_set()
	for command in ['ui.event', 'draft.save', 'mail.send', 'mail.sync', 'calendar.sync',
		'mail.mark_read', 'mail.move', 'mail.download', 'mail.attach', 'mail.html', 'mail.layout',
		'account.sign_in', 'mail.search', 'calendar.save', 'contacts.addresses'] {
		perms.grant(capabilities.Capability{
			window:  window_name
			command: command
			scopes:  [app_origin]
		})
	}

	webview.default_protocol_registry().set_csp(content_policy)
	mut view := webview.create(
		title:         'Voodoo — Client Email & Calendrier'
		url:           '${app_origin}/index.html'
		width:         window_width
		height:        window_height
		min_width:     min_window_width
		min_height:    min_window_height
		app_id:        'voodoo'
		csp:           content_policy
		on_new_window: fn [mut ui] (request webview.NewWindowRequest) webview.NewWindowDecision {
			ui.open_link(request.url)
			return webview.NewWindowDecision{}
		}
	)!
	webview.attach_view_bridge(mut view, mut router, perms, window_name, app_origin)!
	mut queue := ipc.new_dispatch_queue(router, ipc_workers, ipc_queue_size)!
	attach_queue(mut view, mut queue)!
	ui.connect_view(view)
	webview.run_view(view)!
}

// attach_queue exécute les commandes sur des threads de travail : par défaut,
// Vulpi les exécute dans le thread de la fenêtre et un envoi la figerait.
fn attach_queue(mut view webview.WebView, mut queue ipc.DispatchQueue) ! {
	$if linux {
		if mut view is webview.LinuxWebView {
			view.attach_async_queue(mut queue)
			return
		}
	} $else $if darwin {
		if mut view is webview.DarwinWebView {
			view.attach_async_queue(mut queue)
			return
		}
	} $else $if windows {
		if mut view is webview.WindowsWebView {
			view.attach_async_queue(mut queue)
			return
		}
	}
	return error('exécution en arrière-plan indisponible sur ce système')
}

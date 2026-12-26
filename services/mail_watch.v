module services

import domain
import protocols.imap
import security
import sync
import time

// Une connexion perdue plus tôt que cela n'est pas reprise aussitôt.
const steady_after = time.minute
const pause_after_failure = 4 * time.minute

struct WatchState {
	is_active bool
	// Pas de nouvel essai avant cette heure.
	retry_at   time.Time
	is_useless bool // le serveur ne sait pas prévenir
}

// MailWatch garde une connexion par compte et appelle `changed` dès que le
// serveur annonce un message. Elle ne reçoit rien elle-même.
@[heap]
pub struct MailWatch {
	credentials security.CredentialStore
	changed     fn () @[required]
mut:
	mu         &sync.Mutex = sync.new_mutex()
	generation int
	states     map[string]WatchState
}

pub fn new_mail_watch(credentials security.CredentialStore, changed fn ()) &MailWatch {
	return &MailWatch{
		credentials: credentials
		changed:     changed
	}
}

// follow surveille un compte, si ce n'est déjà fait. À appeler après une
// réception réussie : le trousseau est ouvert et les identifiants sont bons.
pub fn (mut w MailWatch) follow(account domain.Account) {
	w.mu.lock()
	defer {
		w.mu.unlock()
	}
	state := w.states[account.id]
	if state.is_active || state.is_useless || time.now() < state.retry_at {
		return
	}
	w.states[account.id] = WatchState{
		is_active: true
	}
	spawn w.run(account, w.generation)
}

// reset oublie tous les comptes ; les connexions ouvertes se ferment peu après.
pub fn (mut w MailWatch) reset() {
	w.mu.lock()
	w.generation++
	w.states = map[string]WatchState{}
	w.mu.unlock()
}

fn (mut w MailWatch) is_current(generation int) bool {
	w.mu.lock()
	defer {
		w.mu.unlock()
	}
	return w.generation == generation
}

fn (mut w MailWatch) run(account domain.Account, generation int) {
	started := time.now()
	mut is_useless := false
	w.watch(account, generation) or { is_useless = err is imap.IdleUnsupported }
	was_steady := time.now() - started > steady_after
	w.mu.lock()
	is_current := w.generation == generation
	if is_current {
		w.states[account.id] = WatchState{
			is_useless: is_useless
			retry_at:   if was_steady { time.now() } else { time.now().add(pause_after_failure) }
		}
	}
	w.mu.unlock()
	if is_current && was_steady {
		// Une réception réussie relancera la surveillance.
		w.changed()
	}
}

fn (mut w MailWatch) watch(account domain.Account, generation int) ! {
	password := w.credentials.get(security.account_key(account.id))!
	mut watcher := imap.new_watcher(account.incoming)
	defer {
		watcher.close()
	}
	watcher.open(password)!
	stopped := fn [mut w, generation] () bool {
		return !w.is_current(generation)
	}
	if !stopped() {
		// Un message a pu arriver depuis la dernière réception.
		w.changed()
	}
	for watcher.wait(stopped)! {
		w.changed()
	}
}

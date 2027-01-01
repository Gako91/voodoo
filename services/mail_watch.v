module services

import domain
import protocols.imap
import sync
import time

// A connection lost sooner than this is not resumed at once.
const steady_after = time.minute
const pause_after_failure = 4 * time.minute

struct WatchState {
	is_active bool
	// No new attempt before this time.
	retry_at   time.Time
	is_useless bool // the server cannot notify
}

// MailWatch keeps one connection per account and calls `changed` as soon as the
// server announces a message. It does not receive anything itself.
@[heap]
pub struct MailWatch {
	changed fn () @[required]
mut:
	access     &Access
	mu         &sync.Mutex = sync.new_mutex()
	generation int
	states     map[string]WatchState
}

pub fn new_mail_watch(access &Access, changed fn ()) &MailWatch {
	return &MailWatch{
		access:  access
		changed: changed
	}
}

// follow watches an account, unless it already does. Call it after a successful
// sync: the keyring is open and the credentials are right.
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

// reset forgets all accounts; open connections close shortly after.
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
		// A successful sync will start watching again.
		w.changed()
	}
}

fn (mut w MailWatch) watch(account domain.Account, generation int) ! {
	secret := w.access.secret(account)!
	mut watcher := imap.new_watcher(account.incoming)
	defer {
		watcher.close()
	}
	watcher.open(secret) or {
		w.access.check(account, err)
		return err
	}
	stopped := fn [mut w, generation] () bool {
		return !w.is_current(generation)
	}
	if !stopped() {
		// A message may have arrived since the last sync.
		w.changed()
	}
	for watcher.wait(stopped)! {
		w.changed()
	}
}

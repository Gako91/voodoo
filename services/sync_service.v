module services

import domain
import sync_engine

pub struct SyncService {
pub mut:
	mail_sync     sync_engine.MailSyncEngine
	contact_sync  sync_engine.ContactSyncEngine
	calendar_sync sync_engine.CalendarSyncEngine
	is_syncing    bool
}

pub fn new_sync_service(
	mail_sync sync_engine.MailSyncEngine,
	contact_sync sync_engine.ContactSyncEngine,
	calendar_sync sync_engine.CalendarSyncEngine
) SyncService {
	return SyncService{
		mail_sync:     mail_sync
		contact_sync:  contact_sync
		calendar_sync: calendar_sync
		is_syncing:    false
	}
}

pub fn (mut s SyncService) sync_all(account domain.Account, password string) ! {
	s.is_syncing = true
	defer {
		s.is_syncing = false
	}

	s.mail_sync.sync_account(account, password)!
	s.contact_sync.sync_account(account, password)!
	s.calendar_sync.sync_account(account, password)!
}

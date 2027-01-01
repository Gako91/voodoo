# Roadmap

## 1. Interface and navigation (`views`, `main.v`)

Done:
- Navigation (mail, calendar, contacts, settings) and HTML rendering in Vulpi.
- Selecting folders and messages, marking as read, replying.
- Compose form connected to SMTP, with attachments and a persistent draft.
- Local creation, editing and deletion of accounts, contacts and events.

## 2. Storage (`storage`)

Done:
- Repositories for accounts, folders, mail, contacts, calendars, draft and settings, with parameterized SQLite queries.
- Fixed location for the database with an atomic migration (`location.v`) and safe downloads (`download.v`).

To do:
- `FOREIGN KEY` constraints (`ON DELETE CASCADE`) on the contact detail tables.

## 3. Network protocols and security (`protocols`, `security`)

### 3.1 IMAP, SMTP, MIME

Done:
- Folders and the last 50 messages through a copy of `net.imap` fixed for Exchange (`protocols/netimap`), then tracking of every message already received and loading of older ones on demand (marking as read, moving and deleting by UID).
- MIME decoding, HTML to text, attachment downloads.
- Sending through Voodoo's own SMTP client (`net.smtp` does not allow setting headers), with attachments (25 MB at most), replies tied to their conversation (`Message-ID`, `In-Reply-To`, `References`), reply all, forwarding with attachments (read from the server when sending), and a copy in Sent through `APPEND` (except Gmail and Outlook, which do it themselves).
- New messages announced at once by the server (`IDLE`, one connection per account; otherwise a sync every 5 minutes), with a notification that can be turned off in the settings.
- HTML layout of messages, read with its inline images, rewritten from a list of allowed elements, then shown in a frame without scripts or requests; remote images on demand, links opened in the browser, plain text always available.
- OAuth2 sign-in for Google and Microsoft in the browser (PKCE, redirect to this computer), tokens renewed before they expire, XOAUTH2 for IMAP, `IDLE` and SMTP. The client ID is entered in Voodoo.

To do:
- Try a real Google account (Microsoft: done).
- Client IDs shipped with Voodoo (requires verification by Google).

### 3.2 CalDAV

Done:
- Reading calendars (discovery, `REPORT`, iCalendar with time zones, recurrences and exceptions), from one year before today to two years after; compared with dateutil and tried with Radicale.
- Creating, editing and deleting; only the lines concerned change in the file, and nothing is written if the event has changed elsewhere in the meantime (ETag). For a recurring event, one date at a time; meetings with guests stay read-only. Tried with Radicale.

To do:
- Edit a whole series, create a recurrence, choose which calendars are shown.
- Try Google Calendar (OAuth2 token).

### 3.3 CardDAV

Done:
- Reading address books (discovery, cards requested in batches, vCard 3.0 and 4.0); an address book is only read again if it has changed. Groups and photos are ignored. Tried with Radicale.
- Creating, editing and deleting; only the lines concerned change in the card, and nothing is written if it has changed elsewhere in the meantime (ETag). Tried with Radicale.

To do:
- Edit postal addresses.
- Try Nextcloud and iCloud.
- Google contacts (OAuth2 token).

### 3.4 Outlook calendars and contacts (`graph`)

Done:
- Reading, creating, editing and deleting through Microsoft Graph, with a token separate from the mail one; only the changed fields are sent. Meetings with guests stay read-only (editing them would write to the guests); for a recurring event, one date at a time.

To do:
- Calendars shared by other people, answers to invitations.

### 3.5 Security (`security`)

Done:
- Passwords, long-lived tokens and secret codes in the system keyring (libsecret through Vulpi); TLS with the system's root certificates.

## 4. Background work (`sync_engine`, `services`)

Done:
- Sending, syncing mail and calendars, marking as read, downloading and picking files run on Vulpi's DispatchQueue (13 workers), without blocking the interface, and report their errors.

## 5. Search, interface and tests

### 5.1 Search

Done:
- Instant filtering of the displayed list in the page; Enter searches every folder and account (FTS5, accents ignored, beginnings of words accepted).
- On demand, search on the server (`IMAP SEARCH`) in every folder; messages found this way are kept apart, so that the list of their folder has no gaps.
- All the unread messages of an account, including those Voodoo has not received yet (`IMAP SEARCH UNSEEN`).

### 5.2 Interface

Done:
- Contacts suggested while typing recipients (To, Cc, Bcc).
- Bubble when hovering over a sender, to add them to the contacts (online or local).
- Plain-text signature for each account, visible while writing and switched with the sender.
- Account picker, usual folders as icons, inboxes of all accounts gathered, compact layout, light, dark and system themes, keyboard shortcuts.
- Guided tour on first launch, then on demand, on a made-up application in memory.
- English and French interface (`i18n`), with a test that checks that no translation is missing.

### 5.3 Tests

Done:
- 48 `*_test.v` files, run with `v test .`.

To do:
- Dedicated tests for `storage/account_repo.v`, `storage/folder_repo.v` and `storage/calendar_repo.v`.

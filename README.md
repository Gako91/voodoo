# Voodoo

[![Tests](https://github.com/Gako91/voodoo/actions/workflows/tests.yml/badge.svg)](https://github.com/Gako91/voodoo/actions/workflows/tests.yml)

Voodoo is a desktop mail client with a calendar and contacts. It is written in
[V](https://vlang.io), and its interface runs in a
[Vulpi](https://github.com/vulpi-apps/vulpi) window.

![The mail view in Voodoo, with the demo data](docs/mail.png)

> Voodoo is under development (version 0.0.1). It is developed and tested on Linux;
> other systems have not been tried.

## What Voodoo can do

**Mail** (IMAP and SMTP)
- several accounts, with a view that gathers every inbox;
- reply, reply all, forward, attachments (25 MB at most) and a draft that is kept;
- a signature for each account;
- search in received messages, then on the server on demand;
- a list of all the unread messages of an account;
- contacts suggested while you type a recipient;
- a sender added to your contacts by hovering over their name;
- moving and deleting on the server;
- a notification as soon as a message arrives;
- HTML messages shown without scripts, with remote images hidden by default.

**Calendar**
- CalDAV calendars, read and write;
- Outlook calendars, read and write;
- a local calendar.

**Contacts**
- Outlook contacts, read and write;
- CardDAV contacts, read and write;
- local contacts.

The interface is available in English and French. It follows the language of the system,
and can be changed in the settings.

**Current limits**: messages are sent as plain text only, a recurring event is edited one
date at a time, and meetings with guests are read-only. What comes next is in
[ROADMAP.md](ROADMAP.md).

## Install

You need [V](https://github.com/vlang/v) from December 26, 2026 or later (commit
`d339825`; the version number 0.5.3 is not enough), GTK 3, WebKitGTK 4.1 and SQLite.
Passwords are kept by libsecret, which needs a keyring (GNOME Keyring, for example).

On Debian or Ubuntu:

```sh
sudo apt install build-essential git pkg-config libgtk-3-dev libwebkit2gtk-4.1-dev libsqlite3-dev libsecret-1-0
```

Then:

```sh
git clone https://github.com/Gako91/voodoo.git
git clone https://github.com/vulpi-apps/vulpi ~/.vmodules/vulpi
git -C ~/.vmodules/vulpi checkout 25e3129
cd voodoo
v -o voodoo .
```

`25e3129` is the version of Vulpi that Voodoo is tested with. The published version
0.25.0 is too old: it does not compile with this V.

## Run

```sh
./voodoo --demo   # explore the interface with made-up data, without an account
./voodoo          # use your own accounts
```

On first launch, a guided tour shows the essentials on made-up messages. It can be started
again from the settings. Then add an account:

- **With a password**: enter the SMTP and IMAP servers, and the CalDAV and CardDAV
  addresses if you have an online calendar or online contacts.
- **Gmail or Outlook**: you sign in through the browser (OAuth2). Voodoo is not registered
  with Google and Microsoft yet: you have to create your own client ID there. Voodoo shows
  the steps.

Outlook has been tried with a real account; Gmail has not yet.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| `↑` `↓` | move through the list |
| `N` | write a message |
| `R` | reply |
| `A` | reply all |
| `F` | forward |
| `Delete` | delete the open message |
| `/` | filter the list; `Enter` then searches every folder |
| `F5` | refresh |
| `Ctrl` + `Enter` | send |
| `Esc` | close |
| `1` to `4` | mail, calendar, contacts, settings |

## Your data

- Received mail, calendars and contacts are copied to
  `~/.local/share/voodoo/voodoo.db`. This database is **not encrypted**.
- Passwords and sign-in tokens are in the system keyring, not in the database.
- Voodoo connects directly to your providers, with no server in between.

## Contributing

Contributions are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) describes the code, the tests
and how to translate Voodoo into another language.

## License

[MIT](LICENSE). `protocols/netimap` is a modified copy of `net.imap`, from the V standard
library: see its [license](protocols/netimap/LICENSE).

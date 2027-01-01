# Contributing to Voodoo

Thank you for your interest. Code, comments, commit messages, issues and pull requests are
in English. For anything larger than a fix, please open an issue first, so that we can agree
on the approach before you spend time on it. [ROADMAP.md](ROADMAP.md) lists what is left to do.

## Getting started

Install V and Vulpi as described in the [README](README.md#install), then:

```sh
./voodoo --demo   # made-up data, in memory: nothing is sent or saved
v test .          # every test
v fmt -verify .   # formatting; `v fmt -w .` fixes it
```

The tests need neither a network nor an account: they play the servers themselves.

## Where things are

| Folder | Role |
| --- | --- |
| `domain/` | shared types and rules |
| `storage/` | SQLite database; no SQL anywhere else |
| `protocols/` | IMAP, SMTP, MIME, CalDAV, CardDAV, iCalendar, vCard, OAuth2, Microsoft Graph |
| `sync_engine/` | reading the accounts |
| `services/` | network operations, run in the background |
| `security/` | system keyring |
| `i18n/` | translations |
| `app/` | application state and responses to actions |
| `views/` | HTML, CSS and JavaScript of the interface |
| `main.v` | window and exchanges with the page |

V produces the HTML, and `views/assets/app.js` displays it and sends events back. Network
work never blocks the interface: a handler in `main.v` takes a request from the state
under a lock, works without the lock, then stores the result under the lock.

## Rules that matter

- Text from outside (messages, contacts, servers) goes through `markup.esc` before it
  reaches the page.
- Passwords and tokens go to the system keyring, never to the database, logs or tests.
- Passwords only travel over encrypted connections.
- Existing databases must keep opening: a new column goes through `add_column` in
  `storage/database.v`.
- A change comes with a test. Use made-up addresses such as `zoe@example.com`.

## Texts and translations

Texts shown to the user are written in English in the code and passed to `i18n.tr`:

```v
i18n.tr('Server unreachable: {0}', host)
i18n.trn(count, '{0} message', '{0} messages')
```

The first argument is always a literal, with `{0}`, `{1}`… for the values. A literal kept in
a constant is wrapped in `i18n.mark`, then translated when it is shown. Each text needs an
entry in `i18n/fr.json`; `v test i18n` lists those that are missing or unused. If you do not
speak French, say so in the pull request and we will add them.

To add a language, copy `i18n/fr.json` to `i18n/<code>.json`, translate the values, and add
a line to `languages` in `i18n/i18n.v`. It then appears in the settings.

## Pull requests

- One subject per pull request, with a short description of what changes for the user.
- Run the tests and the formatting check first. GitHub runs both again on each pull request,
  on Ubuntu 24.04; they must pass before it is merged.
- Say what you tried by hand, and with which server or provider if the change touches one.

# Voodoo

Voodoo est un client de messagerie pour le bureau, avec agenda et contacts. Il est
écrit en [V](https://vlang.io), et son interface s'affiche dans une fenêtre
[Vulpi](https://github.com/vulpi-apps/vulpi).

![Le courrier dans Voodoo, avec les données de démonstration](docs/courrier.png)

> Voodoo est en cours de développement (version 0.0.1). Il est développé et essayé
> sous Linux ; les autres systèmes n'ont pas été essayés.

## Ce que Voodoo sait faire

**Courrier** (IMAP et SMTP)
- plusieurs comptes, avec une vue qui réunit toutes les réceptions ;
- réponse, réponse à tous, transfert, pièces jointes (25 Mo au plus) et brouillon conservé ;
- signature propre à chaque compte ;
- recherche dans les messages reçus, puis sur le serveur à la demande ;
- liste de tous les messages non lus d'un compte ;
- contacts proposés pendant la saisie d'un destinataire ;
- ajout d'un expéditeur aux contacts, au survol de son nom ;
- déplacement et suppression sur le serveur ;
- notification dès l'arrivée d'un message ;
- affichage des messages HTML sans script, images distantes masquées par défaut.

**Agenda**
- agendas CalDAV, en lecture et en écriture ;
- agendas Outlook, en lecture et en écriture ;
- agenda local.

**Contacts**
- contacts Outlook, en lecture et en écriture ;
- contacts CardDAV, en lecture seule ;
- contacts locaux.

**Limites actuelles** : les messages sont envoyés en texte seul, un événement périodique
se modifie une date à la fois, et les réunions avec invités comme les contacts CardDAV
sont en lecture seule. La suite prévue est dans
[ROADMAP.md](ROADMAP.md).

## Installer

Il faut [V](https://github.com/vlang/v) du 26 décembre 2026 ou plus récent (commit
`d339825` ; le numéro 0.5.3 ne suffit pas), GTK 3, WebKitGTK 4.1 et SQLite. Les mots de
passe sont gardés par libsecret, qui a besoin d'un trousseau (GNOME Keyring, par exemple).

Sous Debian ou Ubuntu :

```sh
sudo apt install build-essential git pkg-config libgtk-3-dev libwebkit2gtk-4.1-dev libsqlite3-dev libsecret-1-0
```

Puis :

```sh
git clone https://github.com/Gako91/voodoo.git
git clone https://github.com/vulpi-apps/vulpi ~/.vmodules/vulpi
git -C ~/.vmodules/vulpi checkout 56e2814
cd voodoo
v -o voodoo .
```

`56e2814` est la version de Vulpi avec laquelle Voodoo est essayé. La version publiée
0.25.0 est trop ancienne : elle ne compile pas avec ce V.

## Lancer

```sh
./voodoo --demo   # découvrir l'interface avec des données fictives, sans compte
./voodoo          # utiliser ses propres comptes
```

Au premier lancement, une visite guidée montre l'essentiel sur des messages fictifs. Elle
peut être relancée depuis les paramètres. Ajoutez ensuite un compte :

- **Avec un mot de passe** : indiquez les serveurs SMTP et IMAP, et les adresses
  CalDAV et CardDAV si vous avez un agenda ou des contacts en ligne.
- **Gmail ou Outlook** : la connexion se fait dans le navigateur (OAuth2). Voodoo n'est
  pas encore déclaré auprès de Google et de Microsoft : vous devez y créer votre propre
  identifiant client. Les étapes sont affichées dans Voodoo.

Outlook a été essayé avec un vrai compte ; Gmail pas encore.

## Raccourcis clavier

| Touche | Action |
| --- | --- |
| `↑` `↓` | parcourir la liste |
| `N` | écrire un message |
| `R` | répondre |
| `A` | répondre à tous |
| `F` | transférer |
| `Suppr` | supprimer le message ouvert |
| `/` | filtrer la liste ; `Entrée` cherche ensuite dans tous les dossiers |
| `F5` | actualiser |
| `Ctrl` + `Entrée` | envoyer |
| `Échap` | fermer |
| `1` à `4` | courrier, agenda, contacts, paramètres |

## Vos données

- Le courrier reçu, les agendas et les contacts sont copiés dans
  `~/.local/share/voodoo/voodoo.db`. Cette base **n'est pas chiffrée**.
- Les mots de passe et les jetons de connexion sont dans le trousseau du système, pas
  dans la base.
- Voodoo se connecte directement à vos fournisseurs, sans serveur intermédiaire.

## Développer

```sh
v test .          # tous les tests
v fmt -verify .   # mise en forme
```

| Dossier | Rôle |
| --- | --- |
| `domain/` | types et règles communes |
| `storage/` | base SQLite ; aucun SQL ailleurs |
| `protocols/` | IMAP, SMTP, MIME, CalDAV, CardDAV, iCalendar, vCard, OAuth2, Microsoft Graph |
| `sync_engine/` | lecture des comptes |
| `services/` | opérations réseau, exécutées en arrière-plan |
| `security/` | trousseau du système |
| `app/` | état de l'application et réponses aux actions |
| `views/` | HTML, CSS et JavaScript de l'interface |
| `main.v` | fenêtre et échanges avec la page |

## Licence

[MIT](LICENSE). `protocols/netimap` est une copie modifiée de `net.imap`, de la bibliothèque
standard de V : voir sa [licence](protocols/netimap/LICENSE).

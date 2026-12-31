Phase 1 : Interaction UI & Navigation Dynamique (views & main.v)
Fait :
- Routage de navigation (nav_mail, nav_calendar, nav_contacts, nav_settings) et rendu HTML Vulpi.
- Sélection de dossiers et e-mails, marquage « lu », réponse.
- Formulaire d'envoi (compose.v) relié à SMTP, avec pièces jointes et brouillon persistant.
- CRUD local des comptes, contacts et événements.

Phase 2 : Requêtes SQL réelles & Persistance (storage)
Fait :
- AccountRepository, FolderRepository, MailRepository, ContactRepository, CalendarRepository, draft_repo et settings_repo avec SQLite paramétré.
- Emplacement fixe de la base avec migration atomique (location.v) et téléchargements sécurisés (download.v).
Reste :
- Contraintes FOREIGN KEY (ON DELETE CASCADE) sur les tables de détails de contacts.

Phase 3 : Protocoles Réseau & Sécurité (protocols & security)
3.1 IMAP / SMTP / MIME :
- Fait : dossiers et 50 derniers messages via une copie de net.imap corrigée pour Exchange (protocols/netimap), puis suivi de tous les messages déjà reçus et chargement des plus anciens à la demande (marquage « lu », déplacement et suppression par UID), décodage MIME / HTML→texte, téléchargement de pièces jointes, envoi SMTP par un client propre à Voodoo (net.smtp ne permet pas de fixer les en-têtes) avec pièces jointes (25 Mo max), réponses rattachées à leur conversation (Message-ID, In-Reply-To, References), réponse à tous, transfert avec les fichiers joints (lus sur le serveur au moment de l'envoi), copie dans « Envoyés » par APPEND (sauf Gmail et Outlook, qui la font eux-mêmes).
- Fait : arrivée des messages signalée aussitôt par le serveur (IDLE, une connexion par compte ; sinon, réception toutes les 5 minutes) et annoncée par une notification, à désactiver dans les paramètres.
- Fait : mise en page HTML des messages, lue avec ses images jointes, réécrite d'après une liste d'éléments permis puis affichée dans un cadre sans script ni requête ; images distantes à la demande, liens ouverts dans le navigateur, texte seul toujours disponible.
- Fait : connexion OAuth2 de Google et Microsoft dans le navigateur (PKCE, retour sur cet ordinateur), jetons renouvelés avant leur fin, XOAUTH2 pour IMAP, IDLE et SMTP. L'identifiant client est saisi dans Voodoo.
- Reste : essai avec un vrai compte Google (Microsoft : fait) ; identifiants client fournis avec Voodoo (vérification par Google nécessaire).
3.2 Protocole CalDAV (caldav) :
- Fait : lecture des agendas (découverte, REPORT, iCalendar avec fuseaux, répétitions et exceptions), d'un an avant à deux ans après aujourd'hui ; comparée à dateutil et essayée avec Radicale.
- Fait : création, modification et suppression ; seules les lignes concernées du fichier changent, et rien n'est écrit si l'événement a changé ailleurs entre-temps (ETag). Pour un événement périodique, une seule date à la fois ; les réunions avec invités restent en lecture seule. Essayé avec Radicale.
- Reste : modifier une série entière, créer une répétition, choix des agendas affichés, essai de l'agenda Google (jeton OAuth2).
3.3 Protocole CardDAV (carddav) :
- Fait : lecture des carnets (découverte, fiches demandées par lots, vCard 3.0 et 4.0) ; un carnet n'est relu que s'il a changé. Les groupes et les photos sont ignorés. Essayé avec Radicale.
- Fait : création, modification et suppression ; seules les lignes concernées de la fiche changent, et rien n'est écrit si elle a changé ailleurs entre-temps (ETag). Essayé avec Radicale.
- Reste : modifier les adresses postales ; essai avec Nextcloud et iCloud ; contacts Google (jeton OAuth2).
3.4 Agendas et contacts Outlook (graph) :
- Fait : lecture, création, modification et suppression par Microsoft Graph, avec un jeton distinct de celui du courrier ; seuls les champs modifiés sont envoyés. Les réunions avec invités restent en lecture seule (les modifier écrirait aux invités) ; pour un événement périodique, une seule date à la fois.
- Reste : agendas partagés par d'autres personnes, réponses aux invitations.
3.5 Sécurité (security) :
- Fait : stockage des mots de passe, jetons durables et codes secrets dans le trousseau système (libsecret via Vulpi) dans credentials.v ; TLS avec certificats racine du système.

Phase 4 : Synchronisation d'arrière-plan (sync_engine & services)
- Fait : envoi, synchronisation mail et agendas, marquage « lu », téléchargement et sélecteur de fichiers exécutés sur le DispatchQueue Vulpi (13 workers), sans bloquer l'UI, avec remontée d'erreurs.

Phase 5 : Recherche, Polissage UI & Tests
5.1 Recherche :
- Fait : filtrage instantané côté page dans la liste affichée ; Entrée cherche dans tous les dossiers et comptes (FTS5, accents ignorés, début de mot accepté).
- Fait : à la demande, recherche sur le serveur (IMAP SEARCH) dans tous les dossiers ; les messages trouvés sont gardés à part, sans trou dans la liste de leur dossier.
- Fait : tous les messages non lus d'un compte, y compris ceux que Voodoo n'a pas encore reçus (IMAP SEARCH UNSEEN).
5.2 Amélioration visuelle :
- Fait : contacts proposés pendant la saisie des destinataires (À, Cc, Cci).
- Fait : bulle au survol d'un expéditeur, pour l'ajouter aux contacts (Outlook ou locaux).
- Fait : signature en texte par compte, visible dans la rédaction et changée avec l'expéditeur.
- Fait : sélecteur de compte, dossiers usuels en icônes, réceptions de tous les comptes réunies, layout compact HTML/CSS, thème clair / sombre / système, raccourcis clavier.
- Fait : visite guidée au premier lancement, puis à la demande, sur une application fictive en mémoire.
5.3 Tests unitaires :
- Fait : 46 fichiers *_test.v (ical/vcard_write, caldav/contacts_edit, ical/vcard, caldav/contacts, address_book, add_sender, ical/write, caldav/edit, signature, tour, reply, unread, all_inboxes, graph, online_edit, search, exchange, oauth, access, sign_in, html, html_safe, watcher, mail_watch, mail_search, thread, wire, mime, ical, caldav, calendar_sync, imap, smtp, mail_service, contact_repo, mail_repo, download, location, views, attachments, compose, draft, events, mail_sync, moves, main).
- Reste : tests dédiés pour storage/account_repo.v, storage/folder_repo.v et storage/calendar_repo.v.

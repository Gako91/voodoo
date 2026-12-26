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
- Décider du sort de storage/attachement_repo.v (stub inutilisé, faute de frappe dans le nom).
- Contraintes FOREIGN KEY (ON DELETE CASCADE) sur les tables de détails de contacts.

Phase 3 : Protocoles Réseau & Sécurité (protocols & security)
3.1 IMAP / SMTP / MIME :
- Fait : dossiers et 50 derniers messages via net.imap, puis suivi de tous les messages déjà reçus (marquage « lu » par UID), décodage MIME / HTML→texte, téléchargement de pièces jointes, envoi SMTP avec pièces jointes (25 Mo max), copie dans « Envoyés » par APPEND (sauf Gmail et Outlook, qui la font eux-mêmes).
- Reste : IDLE, déplacement et suppression sur le serveur, chargement des messages antérieurs à la première réception, en-têtes In-Reply-To / References à la réponse (non exposés par net.smtp.Mail), affichage HTML assaini optionnel, OAuth2.
3.2 Protocole CalDAV (caldav) :
- Reste : authentification, PROPFIND réel, génération et parsing .ics (iCalendar / RFC 5545).
3.3 Protocole CardDAV (carddav) :
- Reste : authentification, PROPFIND réel, génération et parsing .vcf (vCard / RFC 6350).
3.4 Sécurité (security) :
- Fait : stockage des mots de passe dans le trousseau système (libsecret via Vulpi) dans credentials.v ; TLS avec certificats racine du système.
- Reste : supprimer ou implémenter security/crypto.v (vide, inutile tant que le trousseau système suffit).

Phase 4 : Synchronisation d'arrière-plan (sync_engine & services)
- Fait : envoi, synchronisation mail, marquage « lu », téléchargement et sélecteur de fichiers exécutés sur le DispatchQueue Vulpi (7 workers), sans bloquer l'UI, avec remontée d'erreurs.
- Reste : brancher ou nettoyer sync_engine/calendar_sync.v, sync_engine/contact_sync.v, services/sync_service.v et services/calendar_service.v (vide).

Phase 5 : Recherche, Polissage UI & Tests
5.1 Service de recherche (services/search_service.v, vide) :
- Fait : filtrage instantané côté page dans la liste affichée.
- Reste : recherche plein texte locale (SQLite LIKE ou FTS5) et/ou serveur.
5.2 Amélioration visuelle :
- Fait : layout compact HTML/CSS, thème clair / sombre / système, raccourcis clavier.
5.3 Tests unitaires :
- Fait : 15 fichiers *_test.v (mime, imap, smtp, mail_service, contact_repo, mail_repo, download, location, views, attachments, compose, draft, events, mail_sync, main).
- Reste : tests dédiés pour storage/account_repo.v, storage/folder_repo.v et storage/calendar_repo.v.

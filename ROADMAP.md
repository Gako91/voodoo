Phase 1 : Interaction UI & Navigation Dynamique (views & main.v)
1.1 Routage de la navigation :
Intercepter les événements de clic (nav_mail, nav_calendar, nav_contacts, nav_settings) dans handle_ui_event (main.v).
Mettre à jour AppState.current_view via app.execute_command et renvoyer le nouveau rendu HTML à la webview Vulpi.
1.2 Interactivité des formulaires et sélections :
Sélection d'un dossier / d'un e-mail dans la vue Mail.
Formulaire d'envoi de message (vue compose.v) relié au service SMTP.
Formulaire de création / édition de contacts et d'événements.

Phase 2 : Requêtes SQL réelles & Persistance (storage)
2.1 MailRepository : Implémenter les requêtes SQL INSERT, SELECT, UPDATE et DELETE réelles avec db.sqlite pour les e-mails et dossiers.
2.2 ContactRepository : Remplir les méthodes CRUD pour stocker et lire les contacts locaux.
2.3 CalendarRepository : Implémenter la persistance SQLite des agendas et événements.
2.4 AttachmentRepository : Gestion du stockage local des fichiers joints sur le disque.

Phase 3 : Implémentation complète des Protocoles Réseau (protocols)
3.1 Protocole IMAP (imap) :
Fait : dossiers et 50 derniers messages, via net.imap. Seul le marquage « lu » écrit sur le serveur.
Pièces jointes : téléchargement dans le dossier Téléchargements, et envoi (25 Mo au total).
Reste : IDLE, déplacement et suppression sur le serveur, OAuth2.
Décodage des en-têtes et corps de messages MIME / RFC822.
3.2 Protocole CalDAV (caldav) :
Génération et parsing des fichiers .ics (iCalendar / RFC 5545).
3.3 Protocole CardDAV (carddav) :
Génération et parsing des fichiers .vcf (vCard / RFC 6350).
3.4 Sécurité & Chiffrement (security) :
Implémenter le stockage sécurisé et le chiffrement AES des mots de passe (crypto.v et credentials.v).

Phase 4 : Synchronisation d'arrière-plan (sync_engine & services)
4.1 Exécution asynchrone :
Lancer les tâches de synchronisation SyncService en tâche de fond (spawn) pour ne pas bloquer le thread principal de l'UI.
4.2 Gestion des erreurs & notifications :
Remontée des statuts de synchronisation et des erreurs réseau dans la barre de statut de l'application.

Phase 5 : Recherche, Polissage UI & Tests
5.1 Service de recherche (search_service.v) :
Recherche plein texte dans les e-mails et contacts locaux (avec requêtes SQLite LIKE ou FTS5).
5.2 Amélioration visuelle :
Affinement du layout HTML/CSS (views/assets) et support du changement de thème (clair / sombre).
5.3 Tests unitaires :
Écriture des fichiers *_test.v pour chaque module.

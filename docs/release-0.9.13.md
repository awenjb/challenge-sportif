# V0.9.13 — Règlement et centre d’aide

- Règlement facultatif, en texte brut multiligne (12 000 caractères maximum), modifiable par les administrateurs et modérateurs de l’édition depuis Paramètres. Une édition clôturée ou archivée conserve son règlement en lecture seule. Vider le texte supprime le règlement. Le contenu est propre à chaque événement; les modèles et duplications démarrent sans règlement.
- Consultation repliable dans le catalogue public lorsque les aperçus sont autorisés, sur une invitation privée valide après connexion, sur la présentation de l’événement et dans Barèmes. Chargement à l’ouverture uniquement. Les événements privés, cachés et brouillons ne sont pas exposés aux visiteurs non autorisés.
- Centre d’aide public dans le pied de page : deux catégories, Participants et Organisateurs, FAQ statique, sans contact ni tickets, aucune requête Supabase.
- Migration 083 : une table RLS sans accès direct, un lecteur RPC explicitement autorisé pour les aperçus publics et un RPC de rédaction réservé aux gestionnaires de l’édition. Journalisation du changement (sans contenu du texte). Le lecteur SECURITY DEFINER peut apparaître parmi les avertissements intentionnels de l’Advisor; sa recherche est limitée à l’événement autorisé.
- Tests de permissions, visibilité, invitation, suspension, édition clôturée, longueur et effacement. Appliquer la migration 083 sur DEV puis PROD avant publication.

- Migration 084 : masque entièrement le bloc règlement si aucun texte n’est renseigné, sans requête additionnelle. Appliquer 083 et 084 avant publication.

# V0.9.0 - DEV
Appliquer les migrations 065, 066, 067, 068, 069, 070 dans cet ordre, après 064. Les anciennes éditions restent publiques et répertoriées. La migration 065 installe un schéma privé pour les implémentations des RPC et des contrôles côté base; ne pas exposer ce schéma dans PostgREST. Réappliquer les migrations dans leur ordre. Les URL d’invitation doivent être autorisées par les réglages Auth, comme les QR d’équipe.
- Tester deux événements simultanés, public/privé, répertorié/masqué, inscrit/non inscrit/administrateur/modérateur, code régénéré, inscriptions fermées et confirmation après inscription par courriel.
- Un code d’équipe ne donne pas accès à un événement privé: le participant doit rejoindre l’événement d’abord.
- La vue rapide de l’actualité garde son périmètre équipe; la vue complète montre les activités et les succès de l’événement. Les récompenses masquées restent exclues. Les réactions sont enregistrées sans effet sur les scores, et la pagination ne fait pas de polling.
- La duplication copie les paramètres, barèmes et récompenses dans un nouveau brouillon. Les périodes sont décalées et tronquées si nécessaire; les récompenses entièrement hors période sont omises. Codes et QR renouvelés; aucune donnée historique copiée.
- Valider le rendu mobile/desktop, les parcours d’authentification et la confidentialité en environnement de test avant publication. Ne pas déployer sans accord.

- Les événements répertoriés non archivés restent visibles après clôture, avec un statut rouge. L’emblème reprend le catalogue des médailles; il est configurable par les gestionnaires et copié lors de la duplication. Les inscriptions restent fermées après la date de fin.

- Nombre d’inscrits affiché sur toutes les cartes autorisées, y compris les événements privés/archivés du participant. Aucun RPC supplémentaire; zéro est affiché explicitement.

- Confirmation courriel : dans Authentication > URL Configuration, Site URL = https://awenjb.github.io/challenge-sportif/ ; Redirect URLs = https://awenjb.github.io/challenge-sportif/ et https://awenjb.github.io/challenge-sportif/?** (voir docs/auth-email.md). Les liens utilisent la racine GitHub Pages avec marqueur auth et paramètres d’invitation. Tester sur un nouveau compte, y compris sur un autre appareil.

- Revue DEV : interface réservée aux inscrits, catalogue isolé par compte, sélection d’un événement inscrit par défaut, affichage des chargements et erreurs, QR invalidés à la modification du lien, réactions protégées contre les réponses de lecture obsolètes. Vérifier manuellement les transitions mobile/desktop et le callback Auth de production.

- 070 : export personnel v5 conserve succès et horodatages, invitations d’équipe cohérentes avec la fermeture des inscriptions, index de pagination aligné sur le curseur; le bonus d’équipe obtenu reste visible à ses membres même si sa progression est masquée. Les réactions sont possibles sur ces récompenses.

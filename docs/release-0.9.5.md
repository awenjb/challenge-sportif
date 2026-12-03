# V0.9.5

- Tableau de bord : participants actifs, équipes, activités, points, bonus, succès, sports et participation par semaine. Les inscriptions historiques ne sont pas datées dans le modèle existant; aucune courbe d’inscriptions fictive.
- Participants : recherche, filtres, tri, pagination locale, nom d’événement, transfert, accès aux activités et retrait confirmé. Retirer une inscription supprime ses activités et bonus par cascade, sans supprimer le compte; les déclarations collectives sont recalculées.
- Exports CSV par semaine/équipe : participants, classements, activités avec points, bonus, succès et bilan global. Pas de courriels. Les exports détaillés sont paginés par 500; pas de snapshot transactionnel multi-pages.
- Modérateurs : les permissions existantes sont conservées, les nouveaux modérateurs ajoutés depuis la nouvelle interface ont les permissions optionnelles désactivées par défaut. Contrôles serveur pour bonus/succès, barèmes, exports et publication/clôture/archivage. Gestion globale réservée aux administrateurs.
- Journal événementiel : actions explicitement associées à l’événement; les anciennes entrées sans référence d’événement ne sont pas toutes récupérables.
- Appliquer 076 après 075. Publication bloquée tant que release_schema_version() ne renvoie pas 76. Vérifier les permissions et l’interface sur DEV avant PROD.

Le tableau des participants évite les calculs de succès et de bonus détaillés inutiles. Les résultats des classements sont réutilisés dans le centre d’exports. Les semaines écoulées sans activité sont représentées à zéro. L’export reste un export de données consultables par le gestionnaire : la permission désactive les fonctionnalités d’export, mais ne peut empêcher la copie manuelle des données déjà visibles.

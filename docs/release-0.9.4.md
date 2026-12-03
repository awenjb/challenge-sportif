# V0.9.4

- Ma semaine : sélection des semaines écoulées, points sportifs et bonus, classement hebdomadaire officiel, activités, jours actifs, sports et succès distincts obtenus. Comparaison avec la semaine précédente; aucune division par zéro. Le bilan hebdomadaire reste consultable après la clôture.
- Mon bilan sportif : disponible sur l’accueil d’un événement terminé et à la demande dans l’historique du portail. Points, rangs, sports, meilleure semaine, médailles obtenues et agrégats collectifs. Le score est recalculé à partir des données courantes, pas figé dans un snapshot.
- API réservée au participant inscrit (même si ses activités sont privées). Aucun historique individuel d’autrui. Aucun changement de barème ni notification. Pas d’export d’image pour cette version.
- Appliquer les migrations manquantes 071, 072, 073 et 074 dans cet ordre sur DEV puis PROD. Le déploiement Pages n’applique pas les migrations. Vérifier mobile, mode sombre, événements à venir et terminés avant fusion.

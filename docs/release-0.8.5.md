# V0.8.5

Appliquer 064 après 063 dans Supabase SQL Editor. La migration est réexécutable, sans modification des équipes existantes (devise vide par défaut). Vérifier les URL de redirection Auth pour autoriser les liens d’invitation sur GitHub Pages; ne pas rendre publics les codes d’autres équipes. Tester un lien connecté, déconnecté, après confirmation de courriel, une équipe complète, un participant déjà membre et une édition clôturée. Le bilan est dynamique et apparaît après clôture ou fin de la période. Il ne fige pas le classement. Aucun QR ni lien généré n’est stocké en base. Déployer après validation CI et accord explicite.

- Actualisation visible : classement 5 min, accueil/équipe/graphique 10 min, administration 5 min, édition terminée 30 min. Premier affichage et mutations immédiats. Aucun rafraîchissement périodique en arrière-plan. Les résultats finaux ouvrent le classement général.
- La devise et l’emblème sont enregistrés par une seule mise à jour SQL, et l’identité ainsi que le nombre de membres sont synchronisés lors du rafraîchissement des détails de l’équipe. Vérifier aussi l’inscription après confirmation de courriel sur le domaine de production.

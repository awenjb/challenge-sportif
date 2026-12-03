# Publication ZeChallenge 0.8.4

## Supabase (avant la publication web)

- Sauvegarder le projet cible. Vérifier que la 062 a été appliquée, et appliquer les migrations manquantes dans l’ordre si nécessaire. Ne pas relancer schema.sql.
- Exécuter intégralement `supabase/migrations/063_default_bonus_presets.sql` dans SQL Editor. Elle est réexécutable, y compris après une première installation DEV, et ne crée aucun bonus dans les événements existants.
- Contrôle sans modifier les données : `select to_regprocedure('public.admin_create_edition_v4(text,date,date,text,text,boolean,boolean,boolean,boolean,boolean)');` doit renvoyer la signature.
- Sur une édition de test suffisamment longue avec les 34 sports, vérifier 12 bonus automatiques, 6 collectifs, groupe 10 points / 3 autres coéquipiers / 2 jours hebdomadaires. Vérifier les trois cases décochées (y compris groupe à 0 point).
- Tester un quota, les demi-quotas, les trois sports le même jour, et une activité d'équipe sur des dates différentes puis une date commune. Les bonus de groupe et les bonus personnels se cumulent; les collectifs restent au niveau équipe.
- Les bonus sont hebdomadaires du lundi au dimanche, sauf les trois bonus uniques. Les séances de renforcement et de mobilité sont comptées par déclaration. Esprit de famille exige que chaque membre déclare lui-même une activité avec au moins un coéquipier; Tous pour un exige une date commune.

## GitHub Pages

- Attendre les deux jobs CI verts sur le dernier commit DEV; fusionner la PR vers main uniquement après autorisation de publication.
- Le workflow Pages ne migre pas Supabase. Vérifier la version 0.8.4, la création d’édition, le catalogue des bonus, l’aperçu de points et les profils après publication.
- En cas de retour arrière du site, conserver les migrations compatibles et ne pas supprimer les données. Les RPC précédentes restent disponibles.

- Vérifier les liens « Voir les bonus » sur Accueil et Activités, le défilement vers « Bonus possibles » et les descriptions des bonus individuels et collectifs visibles. Réexécuter la dernière 063 si elle a déjà été installée en DEV (nouveau RPC de catalogue).

- Contrôler l’alignement du raccourci « Voir les bonus » à droite de « Points bonus » en mode clair/sombre et sur téléphone; les cartes passent sur une colonne sous 450 px. Vérifier que « Mes activités bonus » contient les jours de bonus de groupe, sans modifier le total des points.

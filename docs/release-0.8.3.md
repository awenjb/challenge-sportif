# Publication 0.8.3

- Production précédente : 0.8.1, migrations jusqu’à 060 dans le dépôt.
- Sauvegarder et vérifier le projet Supabase cible. Exécuter les migrations manquantes jusqu’à 060 si nécessaire, puis 061_default_edition_presets.sql et 062_balanced_sport_preset.sql, dans cet ordre. Ces deux dernières peuvent être réexécutées même si une ancienne version a été installée. Ne pas relancer schema.sql.
- Aucune modification automatique des barèmes ou des succès des éditions déjà créées. Les nouveaux presets ne s'appliquent qu'aux nouvelles éditions.
- Vérifier les 34 sports, la marche à 30 km, 100 % jusqu’au quota puis 50 % (Équilibré) ou 0 % (Classique), et jusqu’à 16 succès personnels et 6 d’équipe.
- Vérifier la création d'un brouillon sans barème et les critères personnalisés « Combinaison de sports spécifiques » et « Quantité sur une seule activité ».
- Après CI verte, fusionner vers main : GitHub Pages compile, teste et publie. Le déploiement web n'applique aucune migration Supabase.
- Vérifier la création d’édition et les profils avec un compte de test en production, ainsi que le pied de page 0.8.3. Ne pas supprimer de données pour revenir à la version précédente.

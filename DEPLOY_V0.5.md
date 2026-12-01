# Déploiement V0.5 — ZeChallenge sportif

## Avant la fusion
- [ ] Vérifier les tests CI du dernier commit sur dev/version-0.5 (build et database).
- [ ] Tester sur Supabase DEV, jamais PROD : deux comptes participants et un admin.
- [ ] Sauvegarder la base PROD (données et schéma) selon les possibilités du projet, vérifier la restauration possible.
- [ ] Confirmer que PROD est à jour jusqu'à 008. Ne pas rejouer schema.sql ni les migrations déjà exécutées.

## Tests manuels DEV
- [ ] Connexion, inscription/confirmation par courriel et récupération de mot de passe.
- [ ] Ajouter, modifier, supprimer une activité ; vérifier points avant/après et quota hebdomadaire, puis comparer accueil, classement et profil.
- [ ] Atteindre le même quota sur deux semaines différentes ; classement points/quotas individuel/équipe.
- [ ] Bonus groupe : 3 autres coéquipiers (si paramétré ainsi), une attribution par semaine, surbrillance.
- [ ] Bonus automatique : seuil cumulé par jour, jours/période, suppression et désactivation.
- [ ] Bonus QR : générer sur l'URL de test accessible au téléphone, ouvrir, se connecter si nécessaire, valider une fois, refuser le doublon ; vérifier redirection Auth et absence du jeton dans les barèmes.
- [ ] Profil propre : changer de nom ; profil d'autrui : aucun bouton de modification ; activité favorite et bonus cohérents.
- [ ] Admin : alterner Challenges/Barèmes/Équipes/Bonus et édition ; vérifier les erreurs/réessais et la création d'un brouillon.
- [ ] Participant non admin : aucun brouillon ni administration ; thème clair/sombre et téléphone.

## Supabase PROD
Exécuter uniquement les migrations non appliquées, dans cet ordre, depuis le même commit que la version déployée :
1. 009_profiles_group_bonus.sql
2. 010_profile_rankings.sql
3. 011_qr_bonus.sql
4. 012_profile_bonus_breakdown.sql
5. 013_profile_activity_points.sql
6. 014_automatic_bonuses.sql
7. 015_profile_name.sql
8. 016_bonus_highlights_catalog.sql
9. 017_quota_rankings.sql
10. 018_profile_quotas.sql
11. 019_favorite_activity.sql

Chaque migration contient sa propre transaction ; en cas d'erreur, arrêter avant la suivante. Ne pas exécuter les fixtures/tests SQL sur PROD. Les éditions existantes conservent leurs barèmes ; le bonus groupe reste désactivé jusqu'à activation explicite.

## Publication
- [ ] Vérifier URL et clé publique PROD dans les variables GitHub Actions ; aucune clé service_role.
- [ ] Vérifier les redirections Auth pour le site et les liens QR avec paramètre bonus.
- [ ] Confirmer les migrations PROD et le résultat des tests DEV.
- [ ] Fusionner PR #6 dans main uniquement après confirmation. Le workflow build + database déclenche Pages.
- [ ] Vérifier le workflow de main, ouvrir le site publié, contrôler connexion, accueil, classements et admin.
- [ ] Générer les QR réels depuis le site PROD.

En cas de problème d'interface, revenir au code V0.4 via revert du merge et redéployer (les nouvelles migrations conservent les RPC historiques). Ne jamais supprimer les nouvelles tables/colonnes pour un simple retour d'interface ; une restauration de base exige un plan spécifique.

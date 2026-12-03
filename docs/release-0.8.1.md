# Déploiement ZeChallenge sportif 0.8.1

## État de départ
- Production (main) : 0.7.5, schéma du dépôt jusqu'à 052.
- Branche : dev/version-0.8.1. Ne pas fusionner avant vérification des migrations et validation manuelle.
- Le workflow GitHub Pages ne modifie pas Supabase. Il déploie uniquement main après succès de la compilation et des tests PostgreSQL isolés.
- Confirmer la version réellement appliquée sur chaque base. La présence d'une migration dans le dépôt ne prouve pas son application.

## Base de données
1. Vérifier le projet cible (DEV, puis production), sauvegarder la base et prévoir une courte fenêtre sans modifications d'activités ou d'administration.
2. Sur chaque base déjà initialisée, appliquer seulement les migrations manquantes, dans cet ordre, via le SQL Editor :
   - 053_team_identity_and_statistics.sql
   - 054_collective_bonuses.sql
   - 055_collective_participation.sql
   - 056_team_size_rewards.sql
   - 057_feed_six_plus_two.sql
   - 058_ranking_movements.sql
   - 059_team_profiles.sql
   - 060_team_consistency.sql
3. Chaque fichier gère sa propre transaction. Ne pas relancer schema.sql sur une base existante, ne pas réappliquer aveuglément une migration déjà exécutée. Arrêter en cas d'erreur.
4. 056 initialise les dates d'affiliation inconnues au jour de la migration. 058 vide le cache des classements, pas les activités. Les scores sont recalculés.

## Validation DEV avant fusion
- Connexion, choix d'édition, déclaration/modification/suppression d'une activité.
- Tableau général, hebdomadaire et quotas; Top 10, Autour de moi (5 avant/5 après), Tous; tester première et dernière place, absence d'équipe et égalités.
- Vérifier scores de l'accueil, classement et profil d'équipe en mode somme puis moyenne, bonus collectifs inclus.
- Cliquer sur les noms d'équipes et de participants; vérifier qu'un autre membre ne peut pas lire le code d'invitation ni les détails privés des bonus.
- Ouvrir et masquer le graphique des membres, changer de semaine, vérifier les états sans données, les erreurs et le rendu mobile.
- Vérifier que le pied de page indique 0.8.1, en mode clair et sombre.
- Admin : créer un bonus collectif visible/masqué, contrôler le seuil de participation, le succès lié à la taille et les points attribués.

## Publication
Après sauvegarde, migrations production et feu vert : fusionner la PR vers main, surveiller les jobs build, database et deploy, puis vérifier le site publié avec un compte de test. Ne pas exposer de clé service_role.

## Retour arrière
Si le déploiement web échoue, arrêter les changements et diagnostiquer avant de réessayer. Le retour au précédent code front-end ne constitue pas un retour arrière de la base; vérifier la compatibilité des RPC. Ne supprimer aucune donnée ni migration pour corriger une erreur de publication. Une restauration de sauvegarde est une opération distincte qui peut perdre les écritures ultérieures.

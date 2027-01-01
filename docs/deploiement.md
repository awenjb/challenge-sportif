# Installation et déploiement

## 1. Créer les environnements

Utiliser un projet Supabase distinct pour chaque environnement (DEV et PROD). Dans le tableau de bord Supabase, ouvrir SQL Editor.

- Base neuve : exécuter une fois [schema.sql](../supabase/schema.sql), puis tous les fichiers de [migrations/](../supabase/migrations/) dans l’ordre numérique, de 002 à 091 pour la V0.11.2.
- Base existante : vérifier la dernière migration effectivement appliquée, sauvegarder données et schéma, puis appliquer seulement les migrations manquantes dans l’ordre. Ne pas rejouer schema.sql ni une ancienne migration isolément.
- Les migrations 039 et 077 doivent être dans leur version finale du dépôt. Ne jamais supprimer/modifier une migration déjà publiée : créer un nouveau fichier numéroté pour toute évolution.
- Arrêter en cas d’erreur avant la migration suivante. Les fichiers contenant une transaction gèrent leur propre commit. Ne jamais exécuter les fixtures ou les tests de tests/sql/ sur DEV contenant des données importantes ou sur PROD.

Vérifier les indicateurs de compatibilité après application (SQL Editor) :

~~~sql
select public.release_schema_version(); -- 91 pour V0.11.2
select public.release_096_ready();     -- true
~~~

## 2. Configurer l’authentification

Dans Authentication > URL Configuration :

- PROD : Site URL https://awenjb.github.io/challenge-sportif/ et redirections autorisées comme indiqué dans [auth-email.md](auth-email.md).
- DEV : Site URL http://localhost:5173/ et redirections locales nécessaires, sans ouvrir les domaines non utilisés.

Configurer les courriels de confirmation et récupération. Pour des inscriptions réelles, prévoir un SMTP adapté et vérifier la délivrabilité. Ne pas désactiver la confirmation des comptes.

Créer le premier compte via le site, confirmer son adresse, puis dans SQL Editor attribuer le rôle administrateur (remplacer l’adresse) :

~~~sql
insert into public.admins(user_id)
select id from auth.users
where email = 'TON_EMAIL'
on conflict do nothing;
~~~

Se reconnecter, puis créer une édition en brouillon. Configurer les barèmes, les dates, la visibilité, le règlement facultatif et les bonus avant publication. Les champs verrouillés à la publication ne sont modifiables que selon les règles de l’application.

## 3. Développer et tester

Copier .env.example vers .env.local et renseigner les valeurs DEV :

~~~dotenv
VITE_SUPABASE_URL=https://YOUR_DEV_PROJECT.supabase.co
VITE_SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY
~~~

Le client public n’est pas une barrière de sécurité : les permissions reposent sur les politiques RLS et les RPC de PostgreSQL. Ne pas utiliser de secret serveur côté client.

Pour chaque modification :

1. Créer une branche dev/version-* ; travailler contre DEV.
2. Exécuter npm ci, npm run format:check, npm test et npm run build.
3. Pour la V0.10.0, vérifier le [scénario de test des programmes](programmes.md) sur la base DEV migrée en 087. Tester au moins deux comptes participants et un administrateur/modérateur sur DEV.
4. Vérifier les tests SQL sur une base PostgreSQL 17 jetable, ou via GitHub Actions (voir [maintenance.md](maintenance.md)).

## 4. Publier sur GitHub Pages

Dans Settings > Pages > Build and deployment, choisir GitHub Actions. Dans Settings > Secrets and variables > Actions > Variables, configurer :

- VITE_SUPABASE_URL : URL du projet PROD.
- VITE_SUPABASE_ANON_KEY : clé publique publishable ou anon du projet PROD.

Les variables sont intégrées au bundle navigateur : jamais de service_role, secret Supabase ou mot de passe de base.

Le [workflow Pages](../.github/workflows/pages.yml) teste et compile les branches dev/version-* et les PR vers main ; il déploie uniquement main après le succès du build, des tests SQL et du contrôle de compatibilité PROD. Il n’applique aucune migration.

Avant fusion sur main :

- Vérifier la CI, sauvegarder PROD et appliquer les migrations requises depuis le commit à publier.
- Vérifier les deux RPC de compatibilité ci-dessus.
- Tester la nouvelle version sur DEV (auth, édition publique/privée, invitation par lien et QR, barèmes, déclaration d’activité, classements, bonus, succès, équipe, bilan PNG et administration).
- Fusionner sans force-push. Vérifier le déroulement du workflow main et ouvrir le site publié.

En cas de problème frontend, envisager un revert du commit seulement si cette version reste compatible avec la base actuelle. Ne jamais supprimer des tables ou annuler arbitrairement des migrations pour revenir à une ancienne interface. Les restaurations de données nécessitent un plan spécifique.

## 5. Contrôles opérationnels

- Vérifier périodiquement Supabase Advisor, les logs, l’usage, et les droits RLS/RPC. Les fonctions SECURITY DEFINER utilisées pour accéder aux données protégées doivent toujours vérifier le périmètre et les permissions du demandeur.
- Vérifier les redirections Auth lorsqu’une URL ou un domaine change, notamment les invitations privées et les liens bonus.
- Les tests SQL de CI simulent Auth sous PostgreSQL 17 ; ils ne remplacent pas les tests réels sur Supabase DEV.

### Test de réactivité V0.10.2
Sur DEV migré en 088, créer un challenge avec un quota de marche de 30 km/semaine et un bonus automatique de quota atteint. Déclarer successivement deux marches de 20 km dans la même semaine, puis une course de 5 km. Vérifier que la quantité cumulée est de 40 km, que le quota n’est compté qu’une fois, que le formulaire et le détail des points restent utilisables pendant l’actualisation des bonus, et que le classement change dès sa prochaine lecture. Modifier ou supprimer une marche : le quota et les points doivent diminuer conformément au barème. Tester également une session avec le réseau ralenti et un second compte ouvert sur le classement. Consulter les logs Supabase en cas d’erreur ou de temps d’attente anormal (requêtes RPC, erreurs 57014/55P03/40P01, et limites de ressources).

### Test de cohérence V0.10.3

Sur DEV après la migration 089, vérifier un quota de 30 km avec les déclarations 0,2 + 25,9 + 3,9 km. Le quota doit apparaître atteint localement, dans le profil, le classement, le fil d’activité et les récompenses. Un quota ou plafond de zéro reste une limite de calcul du barème mais ne constitue pas un quota à atteindre. Tester un succès « quantité sur une seule activité » à 28 km : les 30 km cumulés ne doivent pas le valider, et sa progression doit être la plus longue activité (25,9 km). Tester une combinaison de sports, le bonus collectif de quotas et les déclarations d’un programme sur réseau ralenti. Les tests intégrés utilisent uniquement la base jetable CI.

### Test du bilan sportif V0.11.0

Après la migration 090, ouvrir Mon bilan depuis un compte inscrit à des challenges et programmes. Vérifier les années, les déclarations, les unités, les succès, les points par challenge et l’assiduité pondérée aux séances dues. Un compte neuf ne doit rien voir et un utilisateur ne doit jamais recevoir le bilan d’un autre compte. Les anciennes déclarations non liées restent comptées séparément.

### Test des déclarations multi-événements V0.11.2

Après la migration 091, inscrire un compte à deux challenges compatibles et à un programme. Vérifier la présélection des challenges, le choix facultatif d’une séance compatible, les quotas et points distincts, et le comptage unique dans Mon bilan. Tester un compte avec un seul événement, une séance déjà déclarée, deux séances possibles du même programme, une activité dépassant un quota et une modification/suppression indépendante. Une déclaration partagée est atomique ; la répétition de la même requête ne doit pas créer de doublons.

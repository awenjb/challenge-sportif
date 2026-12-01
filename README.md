# Challenge sportif

Application React / TypeScript / Vite + Supabase PostgreSQL. Version 0.1, en français.

## Local
Node.js 22. Copier .env.example vers .env.local, remplir les variables, puis npm install, npm test, npm run dev et npm run build. Sans configuration Supabase, une page de prévisualisation affiche les barèmes uniquement.

## Supabase
1. Créer un projet Free. Dans SQL Editor, exécuter une seule fois supabase/schema.sql sur une base neuve.
2. Authentication > URL Configuration : Site URL https://awenjb.github.io/challenge-sportif/ ; ajouter cette URL et http://localhost:5173/ aux redirect URLs. Configurer l'envoi de courriels (SMTP personnalisé recommandé pour les inscriptions réelles).
3. Copier l'URL du projet et sa clé publishable (ou anon) dans les variables GitHub Actions VITE_SUPABASE_URL et VITE_SUPABASE_ANON_KEY (Settings > Secrets and variables > Actions > Variables). Ne jamais publier la clé service_role ni le mot de passe de la base.
4. Après déploiement, créer ton compte par l'interface. Dans SQL Editor, attribuer le rôle admin :
   ```sql
   insert into public.admins(user_id) select id from auth.users where email = 'TON_EMAIL' on conflict do nothing;
   ```
   Se reconnecter. Créer une édition brouillon, vérifier les barèmes, puis publier.

## GitHub Pages
Settings > Pages > Build and deployment > GitHub Actions. Fusionner la PR une fois validée. Le workflow teste, compile et déploie sur main. Pour redéployer après modification des variables, utiliser Actions > workflow > Run workflow.

## Décisions provisoires
Semaine lundi–dimanche, fuseau America/Toronto, points fractionnaires, aucun arrondi intermédiaire. Au-delà du plein taux, taux par défaut 0%; les activités d'intensité n'ont pas de limite connue. Ces paramètres doivent être confirmés avant publication. Pas de détection de cumul entre activité et intensité. Équipe définitive par édition, classement par somme, sans taille maximale. Les règles sont verrouillées à la publication. Les classements sont accessibles aux comptes authentifiés; les courriels et codes d'invitation ne sont pas publics. Les scores sont calculés en SQL à partir des quantités, jamais acceptés du navigateur. Les activités restent déclaratives. Les exports, modération avancée, édition de profil et suppression de compte restent à développer. Avant ouverture réelle, tester l'authentification, les politiques RLS et les calculs SQL dans un projet de test; prévoir sauvegardes et politique de confidentialité.

## Tests
npm test : tests unitaires du calcul local. npm run build : TypeScript et bundle. Le workflow CI n'utilise pas de clé privée. Aucun test SQL d'intégration n'est exécuté par ce workflow.

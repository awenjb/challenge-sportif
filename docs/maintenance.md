# Maintenir ZeChallenge

## Architecture

L’application est un site statique React/TypeScript compilé par Vite, publié par GitHub Pages. Le client communique avec Supabase Auth et PostgreSQL via le SDK (src/supabase.ts). Les calculs officiels, les permissions et les données sont côté SQL. Les fonctions JavaScript de calcul servent à l’aperçu immédiat : elles ne doivent jamais être considérées comme une autorité pour attribuer des points.

| Besoin | Fichiers principaux |
| --- | --- |
| Navigation, session, contexte d’édition, déclaration d’activité | src/main.tsx, src/app-model.ts, src/RuleTable.tsx |
| Accueil général et catalogue des éditions | src/Landing.tsx, EventPortal.tsx, FeaturedEvents.tsx |
| Administration du site (comptes, accueil, confidentialité, journal global) | src/SiteAdminPanel.tsx |
| Gestion des événements (création, paramètres, modération) | src/AdminPanel.tsx, src/OrganizerTools.tsx |
| Programmes d’entraînement | src/ProgramViews.tsx, ProgramAdmin.tsx, program-utils.mjs, program-xlsx.mjs ; migrations 085 et 086 |
| Outils administratifs communs et périmètre des droits | src/admin-common.tsx, src/admin-utils.mjs |
| Modèles, barèmes et identité d’une édition | src/EventTemplates.tsx, EventDesign.tsx |
| Règlement et aide | src/EventRegulation.tsx, HelpCenter.tsx |
| Activité et actualité | src/ActivityFeed.tsx, ActivityVisibility.tsx |
| Points, quotas et bonus | src/scoring.mjs, automatic-bonus.mjs, group-utils.mjs, collective-bonuses.ts, BonusCatalog.tsx |
| Gestion des bonus | src/BonusActivities.tsx, AutomaticBonusAdmin.tsx, CollectiveBonusAdmin.tsx |
| Profils, équipes, statistiques et succès | ParticipantProfile.tsx, ProfileStatisticsPanel.tsx, TeamProfile.tsx, TeamUpgrade.tsx, SuccessAdmin.tsx, SuccessMedal.tsx |
| Invitation équipe/édition et bonus QR | TeamInvitation.tsx, team-invite.mjs, event-invite.mjs, bonus-utils.mjs |
| Bilans | SportRecap.tsx, ShareableRecap.tsx, recap-utils.mjs, recap-share-utils.mjs |
| Confidentialité et compte | Privacy.tsx, auth-flow.mjs |
| Composants et pictogrammes communs | ui.tsx |
| Styles et palettes | src/style.css, src/styles/ |
| Base de données | supabase/schema.sql, supabase/migrations/ |

Les modules .mjs sont des fonctions JavaScript testables directement avec Node.js ; les fichiers .d.mts donnent leurs signatures TypeScript. Les composants React .tsx utilisent ces modules. Les noms des champs et des RPC en anglais suivent le contrat PostgreSQL ; ne pas les traduire ou renommer arbitrairement.

Les pages `site-admin` et `event-admin` sont indépendantes de la navigation du participant. La sélection administrative est distincte de l’édition active du participant. Le panneau des événements reçoit uniquement les éditions gérables ; l’administration du site ne reçoit aucun identifiant d’édition. Le journal global reste une vue de supervision en lecture seule. La nomination des modérateurs est effectuée dans chaque événement. Les RPC historiques et les droits SQL des challenges classiques restent inchangés. Les programmes utilisent des RPC distinctes.

## Styles

src/style.css importe les modules dans leur **ordre de cascade d’origine**. Les variables CSS de thème sont partagées par les composants, le mode sombre et les palettes d’événement.

- base.css : fondations, navigation, composants et mise en page historique.
- administration-et-statistiques.css : administration, filtres, profils et graphiques.
- tableaux-de-bord-et-equipes.css : accueil d’édition, équipes, succès, médailles, bilans et outils organisateur.
- themes-et-styles.css : palettes, variables sémantiques, Signature, Chrono et Carnet.
- noel.css, halloween.css, aviron.css : décorations propres aux thèmes.
- actualite-aide-bilan.css : actualité enrichie, règlement, aide, export partageable.
- programme.css : calendrier responsive, suivi des séances et éditeur de programme.
- accueil.css : gabarit commun des panneaux de l’accueil, filtres et grilles par type d’événement. Les styles propres aux événements restent dans leur espace; sur les cartes, conserver uniquement la bande de couleur, les emblèmes et les décorations discrètes.

Respecter la portée .event-theme-scope et les attributs data-event-theme / data-event-style. Les images de thème locales résident dans src/christmas/, src/halloween/ et src/rowing/. Les deux noms SVG du favicon restent identiques pour la compatibilité avec les anciens liens ; le PNG 48 px est également utilisé.

## Modifier une fonctionnalité

- Rechercher d’abord le composant correspondant dans le tableau ci-dessus et les tests du même domaine (tests/*.test.mjs).
- Garder l’affichage distinct des règles métier ; placer les transformations pures dans un module testable.
- Les setters React suivent la forme setNom. Nommer les variables selon leur rôle ; commenter surtout les contrôles d’accès, les calculs, l’annulation des requêtes et les cas particuliers.
- Ne pas modifier l’ordre des hooks ou supprimer les protections contre les réponses obsolètes et les doubles écritures.
- Exécuter npm run format après modification. Prettier utilise deux espaces, des apostrophes en JS/TS ; utiliser des noms explicites et éviter l’ajout de commentaires qui répètent le code.
- Ne pas ajouter de dépendance inutile. Le lockfile est versionné ; utiliser npm ci pour reproduire l’installation. Mettre à jour le lockfile lors d’un changement de dépendances.

## Modifier la base

schema.sql est le point de départ historique, pas un schéma de production complet. Les migrations SQL sont conservées pour pouvoir reproduire et auditer la base. Ne pas éditer une migration déjà publiée ; ajouter une migration numérotée, la couvrir par un test SQL, l’ajouter au scénario de CI au bon emplacement et adapter le contrôle de version de schéma du workflow.

Points de vigilance :
- Les dates sportives suivent America/Toronto, les semaines commencent le lundi.
- Le calcul officiel des scores, quotas, bonus et succès doit demeurer en base ; les fonctionnalités frontend ne doivent pas permettre de contourner les verrous d’édition.
- Les permissions distinguent administrateur global, modérateur d’édition, participant, visiteur et compte suspendu. Les activités privées, invitations et règlements respectent leur périmètre.
- Les RPC de lecture agrègent le contexte pour limiter les appels. Vérifier la confidentialité, les index et les performances lorsque les requêtes évoluent.
- Le bilan partageable est exporté en PNG localement, sans serveur ni stockage ; le nom est masqué par défaut, le classement peut être masqué.

## Tests

- npm test : tests unitaires des fonctions .mjs et contrôles de structure/sécurité de l’interface.
- npm run build : vérification TypeScript et compilation.
- npm run format:check : contrôle de format indépendant du comportement.
- tests/sql/run.sh : scénario PostgreSQL 17 de CI, à exécuter uniquement dans une base vide et jetable. Il applique le schéma initial, des données fictives et les migrations en intercalant les tests. Certaines migrations sont volontairement rejouées pour vérifier leur réapplication ; ce scénario n’est pas une procédure de mise à jour de PROD.

En cas de fonctionnalité nouvelle, ajouter un test fonctionnel du calcul et de ses cas limites ; pour une opération SQL, tester également les comptes non autorisés, la suspension et les autres éditions. Ne pas réduire les contrôles de sécurité pour rendre une CI verte.

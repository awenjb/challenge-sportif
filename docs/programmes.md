# Programmes d’entraînement (V0.10.0)

## Préparer un événement

Dans Gestion des événements → Créer un événement, choisir Programme d’entraînement.
Un administrateur global crée l’événement en brouillon. Un modérateur affecté à cet
événement peut préparer le calendrier; la publication/clôture et les exports
collectifs demandent leurs permissions habituelles.

Ajouter au moins une séance active avant publication. Dans Paramètres → Accès et visibilité, répertorier le programme dans le catalogue et ouvrir les inscriptions. Une fois publié, il apparaît dans la catégorie Programmes d’entraînement de Découvrir les événements; le filtre de type est indépendant du filtre de statut. Les événements inscrits et terminés sont également regroupés par type. Chaque séance a une date,
une heure facultative, un titre, un sport, une quantité cible et une unité
librement choisies (ex. 45 min ou 8 km), une description, une intensité et un lien
vidéo HTTPS facultatifs. Les repos et séances annulées ne comptent pas dans
l’assiduité. Une séance ayant reçu une déclaration est verrouillée pour conserver
les objectifs historiques. Le programme peut être dupliqué sans inscriptions
ni déclarations.

## Calendrier et visibilité

L’accueil de chaque programme affiche la semaine en cours, du lundi au dimanche,
avec les détails des séances et un lien de déclaration. L’onglet Programme affiche toutes
les semaines publiées en ordre chronologique; cliquer sur une séance ouvre le détail
dans sa semaine.

Dans Gestion des événements → Programme, le coach peut activer
« Masquer les semaines à venir aux participants ». Les inscrits conservent les
semaines passées et la semaine actuelle. Chaque nouvelle semaine est dévoilée automatiquement
le lundi, selon la date sportive America/Toronto. Le masquage s’applique aussi aux
données renvoyées par Supabase et aux exports personnels. Le coach conserve l’intégralité
du calendrier et peut continuer à l’éditer; l’assiduité ne change pas.
Par défaut, le programme complet est visible.

## Excel

Dans Programme, télécharger **Modèle Excel**. Remplir la feuille Programme sans
modifier ses en-têtes; conserver les dates dans la période de l'événement. Les
dates Excel et les textes ISO (AAAA-MM-JJ) ou JJ/MM/AAAA sont acceptés, ainsi que
les heures Excel ou HH:MM. Les formules ne sont pas importées (coller les valeurs).
Indiquer Oui dans Repos ou Annulée selon le besoin. La colonne Identifiant doit
rester vide pour une nouvelle séance. Les identifiants d'un export permettent
de modifier les séances existantes, quand elles ne sont pas verrouillées.

Importer le .xlsx, examiner l'aperçu et confirmer. Une ligne en erreur annule
toute l'importation. Les lignes identiques déjà présentes sont ignorées.
L'import est limité à 2 000 séances, 10 Mo de XLSX et 20 Mo de XML décompressé.
Chaque séance compte individuellement; plusieurs séances sont possibles le même
jour. Les exports sont effectués localement dans le navigateur, sans service tiers.
Le coach peut exporter le calendrier, ainsi que le bilan de suivi collectif
avec la permission exports; le participant peut exporter son propre suivi.
Pour les grands événements, le bilan peut utiliser une matrice de suivi à la
place des déclarations détaillées, ou l'inverse, avec une indication dans le fichier. Si les deux feuilles détaillées sont trop volumineuses, le bilan et le calendrier restent exportables.

## Suivi et score

Chaque inscrit déclare la quantité réalisée pour une séance du calendrier et
peut la modifier ou la supprimer jusqu'à clôture. Ce n'est pas une déclaration
dans le système de points des challenges classiques.

- Réalisation par séance = min(quantité déclarée / objectif, 1).
- Assiduité = moyenne des réalisations des séances actives à échéance (incluant
  aujourd'hui, en date sportive America/Toronto). Une séance sans déclaration vaut 0.
- Pas de classement chiffré tant qu'aucune séance n'est à échéance.
- Classement individuel facultatif, sans équipes ou bonus de points classiques.
- Succès propres aux programmes : première séance terminée, semaine parfaite,
  20 séances terminées et programme entièrement réalisé.

## Tester avant déploiement

1. Vérifier la connexion à Supabase **DEV** et appliquer les migrations 085, 086 puis 087 après 084 (uniquement les migrations manquantes). Vérifier `select public.release_schema_version();` (87).
2. Sur un compte administrateur, créer un programme public couvrant aujourd'hui
   puis attribuer un modérateur.
3. Créer deux séances échues : une de 60 min et une de 10 km. Ajouter un repos,
   une séance annulée et une séance future. Exporter le calendrier, le réimporter
   sans changement (pas de doublon), puis publier.
4. Inscrire deux participants. Déclarer 30 min puis 15 km avec le premier :
   assiduité de 75 %. Le second doit être à 0 %. Modifier puis supprimer la
   déclaration et vérifier la mise à jour des résultats.
5. Le second participant ne doit pas voir les quantités du premier. Tester
   l'option de classement masqué, la visibilité hebdomadaire (dimanche inclus, lundi suivant masqué), les exports, et vérifier que le modérateur
   sans permission exports ne peut pas récupérer les déclarations individuelles.
6. Clôturer, vérifier le mode lecture seule. Tester aussi un challenge classique
   existant (équipes, activités, points, bonus et classements).

CI : tests JS `program-*.test.mjs` et tests PostgreSQL `tests/sql/training-programs.sql` et `tests/sql/program-week-visibility.sql`, puis `tests/sql/program-release-hardening.sql`.

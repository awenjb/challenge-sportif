# Challenge sportif

Application React / TypeScript / Vite + Supabase PostgreSQL, en français. Version en préparation : 0.8.3.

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
Semaine lundi–dimanche, fuseau America/Toronto, points fractionnaires, aucun arrondi intermédiaire. Au-delà du quota hebdomadaire, taux par défaut 0%; les activités d'intensité n'ont pas de limite connue. Ces paramètres doivent être confirmés avant publication. Pas de détection de cumul entre activité et intensité. Équipe définitive par édition, classement par somme, sans taille maximale. Les règles sont verrouillées à la publication. Les classements sont accessibles aux comptes authentifiés; les courriels et codes d'invitation ne sont pas publics. Les scores sont calculés en SQL à partir des quantités, jamais acceptés du navigateur. Les activités restent déclaratives. Les exports, modération avancée, édition de profil et suppression de compte restent à développer. Avant ouverture réelle, tester l'authentification, les politiques RLS et les calculs SQL dans un projet de test; prévoir sauvegardes et politique de confidentialité.

## Tests
npm test : tests unitaires du calcul local. npm run build : TypeScript et bundle. Le workflow CI n'utilise pas de clé privée. Le workflow exécute aussi les migrations et les tests d’intégration SQL sur PostgreSQL 17 avec Auth simulé.

## Version 0.2 (branche de développement)
Sur le projet Supabase DEV déjà initialisé avec schema.sql, exécuter une seule fois supabase/migrations/002_admin.sql dans SQL Editor. Ne pas relancer schema.sql. Migration transactionnelle et additive; elle conserve les données et le rôle admin. Vérifier le projet et sauvegarder avant migration. Puis git switch dev/version-0.2, git pull, npm install, npm run dev. Le fichier .env.local doit viser DEV uniquement. Ne pas fusionner avant validation SQL/UX et migration de production planifiée.

Onglet Administration : comptes et rôles (pas d'auto-promotion, auto-rétrogradation ni suspension d'un admin), challenges, paramètres, équipes, activités, barèmes, exports et journal. Suspension applicative : connexion Auth toujours possible, mais accès aux données sportives et écritures bloqués. Les données historiques restent dans les classements. Les dates, limites et règles de classement sont verrouillées à la publication. La moyenne inclut tous les membres; un transfert réaffecte tous leurs points à la nouvelle équipe. Archivage = clôture et lecture seule; désarchivage = édition toujours clôturée. Suppression explicite d'une édition brouillon ou archivée avec confirmation par son nom, entraîne suppression de ses données, mais pas des comptes. Les corrections d'activité sont journalisées. Les suppressions ne sont pas réversibles sans sauvegarde. Les exports paginés ne sont pas des instantanés transactionnels; les lancer pendant une période sans modification. Les barèmes exacts Kinovember restent à confirmer.

La migration 002 répare également les profils absents des comptes déjà inscrits avant l’installation du schéma. CI PostgreSQL : base de test isolée, fixture v0.1 avant migration, vérification conservation des données, inscription, droits administrateur et suspension. Ce test simule Auth; il ne remplace pas un test sur Supabase DEV.

## Version 0.3 — moteur avancé (DEV)
Appliquer 003_scoring.sql après 002_admin.sql. Les règles existantes restent inchangées par défaut. En brouillon, les catégories peuvent avoir un second seuil, un troisième taux, un plafond hebdomadaire de points et un arrondi par catégorie/semaine. Le simulateur est dans Administration > Barèmes. L'ordre est paliers, arrondi, plafond. Le cumul d'une même séance entre catégories n'est pas contrôlé. Le règlement officiel Kinovember reste à confirmer.

### V0.3 — suivi des points et ergonomie
Les correctifs de la branche V0.2.1 sont intégrés : statut français, message d'inscription fermé, actions conditionnelles, actualisation des classements et vérification des mutations. Accueil : détail du cumul hebdomadaire par catégorie. L'aperçu compare le score avant et après ajout/modification, même si le sport ou la semaine change. Les tests SQL vérifient les scores officiels avec plafonds, semaines distinctes et moyenne d'équipe. Aucun nouveau script SQL après 003. Les séances déclarées plusieurs fois ne sont pas automatiquement dédupliquées (règle de cumul à définir).

## V0.4 — première itération interface (DEV)
Refonte responsive, thème clair/sombre (préférence stockée localement), navigation avec icônes, cartes de score et suivi hebdomadaire, podium et classements, filtre de l'historique, copie du code d'invitation et interface admin adaptée aux deux thèmes. Aucune migration SQL supplémentaire : utiliser la base déjà migrée en V0.3. Les données et règles de calcul sont inchangées. Vérifier manuellement l'affichage mobile, les deux thèmes et les formulaires avec de vrais comptes.

### V0.4 — descriptions, sports et équipes
Appliquer 004_team_details.sql une seule fois après 003 sur DEV. La description d’édition est facultative (3000 caractères), modifiable même après publication, copiée lors de la duplication. Les pictogrammes sont déduits du nom de la catégorie avec icône générique pour les sports inconnus. La page équipe expose uniquement aux membres actifs de cette équipe les noms affichés, scores et cumuls par sport pour la semaine choisie (aucune adresse courriel ni date individuelle). Les scores utilisent le moteur officiel et le mode somme/moyenne. Podium et trois premières lignes en or, argent, bronze. Aucun bonus ni graphique historique ajouté dans cette itération.

### V0.4 — sports supplémentaires et page équipe
Après 004, exécuter 005_default_sports.sql une fois. Les nouvelles éditions vierges proposent 21 catégories (13 précédentes + 8 nouvelles). Les valeurs provisoires : aviron, escalade, musculation, patinage et ski 1 pt/6 min ; étirements et yoga 1 pt/12 min ; entraînement en circuit 1 pt/3 min. Aucun plafond de quantité par défaut pour ces huit sports ; configurable en brouillon. Les éditions existantes et les duplications gardent leurs barèmes propres. Les nouveaux sports ont un emoji ; les autres pictogrammes restent inchangés. Le code d’invitation est en bas de la page équipe ; actualisation toutes les 60 secondes et au retour sur l’onglet.

### V0.4 — identité ZeChallenge sportif
En-tête : thème, sélecteur d'édition (après connexion), connexion/déconnexion. Pied : ZeChallenge sportif · Version 0.4 · By Awen. Les huit sports utilisent des pictogrammes SVG monochromes comme les autres sports. Les intensités sont affichées en fin de liste dans l'ordre faible, modérée, élevée ; tri côté interface, sans modifier les barèmes ni leur ordre stocké. Le titre de la page équipe inclut le nom de l'équipe. Aucune migration supplémentaire après 005.

### V0.4 — seuils par défaut alignés sur le tableau Kinovember fourni
Appliquer 006_default_thresholds.sql après 005. Pour toute nouvelle édition vierge : intensité faible 1 pt/12 min (5/h), modérée 1 pt/8 min (7,5/h), élevée 1 pt/6 min (10/h), seuil de 300 min par catégorie. Proposition de classement des nouveaux sports : aviron et circuit élevés ; escalade, musculation, patinage, ski modérés ; yoga et étirements faibles. Seuil 300 min pour chacun. Taux excédentaire 0 par défaut (le tableau ne précise pas le taux au-delà). Les règles des éditions existantes, y compris brouillons, restent inchangées. Les catégories génériques d'intensité restent agrégées par catégorie, pas par sport non nommé ; la prévention du double comptage n'est pas intégrée. Aperçu de saisie limité aux points supplémentaires/variation. Correction du pictogramme patinage (le mot patinage contenait 'nage').

### V0.4 — accueil général et progression d'équipe
Appliquer 007_landing_timeline.sql après 006. Le logo ouvre la page générale publique. Administration > Page générale : titre, texte (texte brut, retours à la ligne) et URL YouTube facultative. Vidéo chargée sur clic, uniquement via YouTube-nocookie. Retour au challenge conserve la sélection. Le sélecteur est à droite du logo. La colonne Règles avancées est masquée côté participant, les calculs et l’administration restent inchangés. Équipe : graphique cumulé journalier des membres actuels, jusqu'à aujourd'hui ou la fin de l'édition ; les scores sont recalculés selon les règles officielles, les corrections changent rétroactivement la courbe. Les membres sans activité restent à zéro. Les courbes longues sont échantillonnées au-delà de 1000 jours. Accès aux courbes limité à l'équipe du demandeur.

### V0.4 — aviron en kilomètres et identité sportive
Appliquer 008_rowing_defaults.sql après 007. Pour les futures éditions vierges, l’aviron devient 1 pt/2 km, seuil proposé de 100 km par semaine (50 pts au quota, cohérent avec le seuil de l’aviron précédent). Tous les autres seuils de 006 sont conservés, notamment 300 min par catégorie chronométrée. Les éditions existantes et leurs unités ne sont pas modifiées. Graphique de progression entre le résumé collectif et la liste des membres. Quatre pictogrammes monochromes sous le logo (course, vélo, aviron, natation).

### V0.4 — visibilité des éditions
Les brouillons restent protégés par les politiques RLS existantes et sont aussi filtrés côté requête/interface pour les non-admins. Le statut Publié est masqué dans le sélecteur et le bandeau pour les participants ; les mentions Clôturé et Archivé sont conservées pour expliquer les éditions historiques. Les admins voient tous les statuts. Aucune migration supplémentaire.

### V0.4 — photo de couverture
La page générale utilise une mise en page responsive à deux colonnes (texte et bouton à gauche, photo à droite ; empilés sur mobile), puis la vidéo YouTube en dessous si configurée. Déposer la photographie fournie sous `public/accueil-aviron.webp` (WebP 4:3). Le chemin tient compte du BASE_URL de GitHub Pages. En l’absence du fichier, le texte occupe toute la largeur et aucun cadre d’image cassé n’est affiché. Aucune migration supplémentaire.

## V0.5 — profils et bonus de groupe (DEV)
Migration 009 après 008. Profils privés à l’équipe et au participant, ouverts depuis Mon profil ou les noms des membres, activités paginées. Bonus groupe : nouveaux brouillons 10 pts/semaine, 3 autres coéquipiers, existants désactivés jusqu'à activation explicite dans Administration > Challenges. Paramètres verrouillés après première déclaration (tant qu'il en existe). Déclaration personnelle, sans confirmation ni attribution automatique aux autres. Les coéquipiers sont validés à la déclaration ; les transferts ne suppriment pas les bonus historiques. Le bonus entre dans les scores, courbes et aperçu, sans plafond sportif. Tri alphabétique hors intensités (faible/modérée/élevée en fin). Guide d'intensité, bouton de saisie à droite du bonjour. Aucun déploiement avant tests et migration PROD.

### V0.5 — profils et classement enrichis
Appliquer 010_profile_rankings.sql après 009. Les utilisateurs connectés actifs peuvent consulter les profils des participants de toute édition à laquelle ils ont accès, même hors de leur équipe. Aucun courriel ni identifiant de coéquipier déclaré dans une activité de groupe n’est exposé. Les brouillons restent réservés aux administrateurs. Les noms sont cliquables dans le podium individuel, le tableau individuel et la liste d’équipe. Le bouton Retour du profil est supprimé au profit de la navigation principale. Les nombres d’activités (total ou semaine choisie) sont des comptes de déclarations, non de points ou de bonus ; le nombre collectif est toujours la somme des activités des membres actuels, même en mode moyenne des points. Le RPC leaderboard historique est conservé.

### V0.5 — activités bonus QR
Migration 011 après 010. Administration > Bonus QR : nom, description, points fixes, dates inclusives Toronto dans l’édition, QR PNG généré localement, lien copiable, compteur, activation/désactivation. Chaque compte inscrit actif peut confirmer une seule fois par bonus; une contrainte unique en base empêche les doubles réclamations concurrentes. Les QR sont transmissibles, ils ne prouvent pas la présence physique. Les points restent acquis après désactivation; bonus non modifiables par le participant, inclus dans scores, courbes, profils et classement (1 activité par validation), distincts des barèmes et bonus groupe. Les exports historiques d’activités sportives n’incluent pas les réclamations QR, visibles dans l’onglet bonus par compteur. Générer le QR sur l’URL de production pour diffusion réelle. npm install requis pour qrcode. Vérifier la redirection Auth si création de compte via courriel avec le paramètre bonus.

### V0.5 — historique des bonus dans les profils
Migration 012 après 011. La table d’activités sportives est paginée indépendamment de la table des bonus, qui contient tous les bonus QR réclamés et les bonus groupe réellement obtenus (une fois par semaine). Total des bonus déjà inclus dans le score. Le compteur du classement reste inchangé (sport + QR, sans double comptage des bonus groupe).

### V0.5 — points par activité dans le profil
Migration 013 après 012. Le score sportif hebdomadaire est ventilé par activité selon la date croissante puis l’identifiant (ordre déterministe pour une même journée). Chaque ligne représente la différence du barème officiel avant/après sa quantité cumulée, avec taux, arrondis et plafonds. Le calcul couvre toute l’édition avant pagination. Les bonus restent séparés et les totaux sont inchangés. Les deux tableaux partagent leurs largeurs de colonnes et leurs alignements numériques.

### V0.5 — bonus automatiques et nom de profil
014 : bonus par sport (ou tous), dates inclusives, jours de semaine, seuil journalier cumulé, une fois par période ou par jour. Pas d'heures. Recalcul rétroactif, désactivation retire les points, suppression/modification d'activité recalcule le bonus. Bonus cumulables et distincts du nombre d'activités. 015 : modification du nom affiché sur son propre profil uniquement (RPC authentifié sans paramètre utilisateur, 1–60 caractères), sans modification de courriel ou des identifiants.

### V0.5 — surbrillance et catalogue des bonus
Migration 016 après 015. Le bonus groupe est rattaché à la première activité admissible de la semaine ; le bonus automatique à l’activité qui atteint le seuil quotidien, avec ordre déterministe par identifiant pour une même date. Les points sportifs restent séparés. Catalogue en bas des barèmes : bonus groupe, automatiques actifs non expirés et QR actifs non expirés, sans révéler les jetons QR. Les QR déjà obtenus sont signalés.

### V0.5 — classement des quotas
Migration 017 après 016. Un quota est compté par participant, sport et semaine (lundi), quand le quota hebdomadaire ou le plafond de points est atteint, sans double comptage si les deux le sont. Le nombre est cumulatif sur l’édition, indépendant de la semaine affichée. Le classement par quotas départage les égalités par points cumulés puis nom/identifiant. Équipes : somme des quotas des membres actuels, indépendamment du mode de score. Les bonus ne constituent pas des quotas. Le RPC historique leaderboard_details reste compatible.

### V0.5 — terminologie des quotas
Les libellés participants et administrateurs emploient « quota hebdomadaire », « quota atteint » et « avant le quota ». Le plafond de points reste distinct. Aucun changement de calcul ni de schéma SQL ; les identifiants techniques existants (full_rate_limit notamment) sont conservés.

### V0.5 — quotas dans le profil
Migration 018 après 017. Le compteur cumulatif des quotas apparaît dans le profil de chaque participant. Il utilise le même calcul que le classement et reste indépendant de la semaine sélectionnée et de la pagination.

### V0.5 — direction artistique Sport & esprit d'équipe
Fond crème, identité marine/vert, accent jaune soleil pour récompenses et bouton principal du bloc score. Dégradé sportif et motifs diagonaux, cartes de quotas et bonus cumulés sur l’accueil, surbrillances bonus dorées et quotas vertes. Styles partagés sur profils, classement, équipe, barèmes, administration et page générale; photo existante et préférences clair/sombre conservées. Aucun changement de calcul ni migration supplémentaire.

### V0.5 — activité favorite et édition discrète
Migration 019 après 018. Activité favorite : sport ayant rapporté le plus de points sportifs sur toute l’édition, après quotas, arrondis et plafonds, hors bonus. En cas d’égalité : ordre alphabétique puis identifiant. Aucun point sportif : « À découvrir ». Le bandeau détaillé reste visible pour les admins ; les participants voient une ligne discrète sur l’accueil (description repliable) et les statuts non publiés si nécessaires.

### V0.5 — stabilité de l'administration
Clés React distinctes pour les formulaires Challenges. Les onglets Challenges et Bonus QR chargent uniquement les métadonnées de l'édition (RLS existante), indépendamment du recalcul des classements. Annulation des requêtes obsolètes, délais de chargement bornés, erreurs persistantes avec réessai et distinction entre mutation réussie et actualisation incomplète. Pas de migration.

### V0.5 — accents de couleur par page
Libellé du sélecteur et du bandeau admin : « Édition ». Titres et navigation colorés par fonction : vert activités/progression, marine équipe/barèmes/administration, doré classements/bonus. Cartes hebdomadaires et équipe teintées, titres et tableaux du profil différenciés, cartes d’intensité vert/doré/corail. Palette adaptée au thème sombre, sans changement de données.

### Préparation du déploiement V0.5
Voir [la checklist de publication](DEPLOY_V0.5.md). Les activités et classements sont lus par pages pour éviter la troncature des résultats Supabase. Les mutations réussies restent signalées comme telles même si l’actualisation échoue ; les bonus QR déclenchent aussi une actualisation des données. Aucune migration après 019.

## V0.5.1 — activités bonus et équipe (DEV)
Appliquer 020_team_bonus_details.sql après 019. Les libellés « Activités bonus QR » deviennent « Activités bonus » ; les actions de génération et scan QR restent explicites. Dans chaque carte membre, les bonus réellement obtenus pendant la semaine sélectionnée sont affichés avec nom, date, type, points et total, même si les détails sportifs sont repliés. Les scores et droits d’accès restent inchangés ; aucun jeton QR n’est transmis par le RPC d’équipe. PROD reste en V0.5 jusqu’à validation et migration.

### V0.5.1 — lisibilité et vérification
Le composant équipe sépare désormais résumé, carte membre, activités et bonus. La migration 020 et les styles des bonus sont indentés et commentés. Les anciennes réponses de my_team_details restent compatibles : avant 020, seuls les totaux des bonus sont disponibles. Appliquer 020 sur PROD avant fusion pour obtenir les noms. Le reste des modules historiques n’est pas reformatté dans ce correctif afin de limiter les changements sans rapport.

## V0.6 — performances (DEV)
Appliquer 021_ranking_cache.sql après 020. Actualisation toutes les 5 minutes uniquement sur un écran visible, déduplication des requêtes en cours, chargement par type d’écran et semaine indépendante de l’historique. L’accueil reçoit uniquement son nombre de quotas et les scores de son équipe ; les classements utilisent une requête groupée ; l’équipe charge ses propres détails et courbes ; les activités chargent les coéquipiers actifs et les surbrillances, les barèmes leur catalogue. Le cache PostgreSQL partagé par édition conserve un seul instantané de métriques par semaine demandée (TTL de sécurité 30 min, invalidation immédiate à l’écriture), calculé à la première lecture ou après invalidation transactionnelle par changement d’activité, inscription, équipe, règle ou bonus. Les noms et modes de classement restent lus en direct. Aucun cron, aucun recalcul quand personne ne consulte le site. Les RPC historiques restent disponibles. Tests SQL d’équivalence et d’invalidation, tests JS de visibilité. Les calculs des profils et de l’équipe ne sont pas encore précalculés ; le coût de la reconstruction du cache et la capacité réelle doivent être mesurés sur DEV.

Benchmark SQL synthétique dans `tests/sql/ranking-benchmark.sql` : 100/250/500/1000 comptes, dix activités par compte et équipes de cinq. Compare les anciens RPC, cache froid, cache chaud (moyenne de dix lectures) et synthèse d’accueil. Vérifie l’égalité des résultats ; mesures sans seuil de durée imposé, données annulées par rollback. Ce n’est pas un test de concurrence HTTP ni une estimation garantie de la capacité Supabase Free. Les triggers d’invalidation sont par instruction SQL (une révision par édition affectée), pour éviter d’amplifier les imports en masse.

### V0.6 — validation avant publication
Les clés des données incluent désormais le contexte actif et une révision après mutation : une réponse obsolète ne doit pas alimenter un écran différent ; les sections attendent leurs données, et un changement de page pendant une écriture relance la lecture de l’écran courant après validation. Les erreurs de lecture restent distinctes d’une écriture réussie. Migration 021 uniquement, à confirmer sur PROD avant fusion. Benchmark CI (1000 membres/10000 activités : ancien classement ~253 ms, cache froid ~111 ms, cache chaud ~9 ms, accueil ~1,5 ms ; mesures SQL isolées, pas un test de charge HTTP).

## V0.6.1 — administration des bonus et événements (DEV)
Migration 022 après 021. Administration > Bonus regroupe les activités bonus (QR), les bonus automatiques et le bonus de groupe (configuration déplacée depuis Challenges). Les formulaires de création/configuration sont repliables. Chaque bonus peut être mis en avant indépendamment, sans incidence sur les points. L’accueil affiche un encart Événements uniquement s’il existe des bonus sélectionnés, activés, non expirés, en cours ou à venir. Les bonus d’une édition clôturée/archivée ne sont pas affichés. Les choix sont propres à une édition et désactivés par défaut ; le flux ne contient jamais de jeton QR. Les événements sont inclus dans le RPC existant de synthèse d’accueil, sans requête périodique supplémentaire.

### V0.6.1 — fréquence du bonus de groupe
Migration 023 après 022. Maximum configurable de 1 à 7 jours distincts par semaine (lundi-dimanche), un bonus par jour admissible, les premiers jours admissibles sont retenus. Valeur par défaut 1, scores existants inchangés à la migration. La fréquence seule peut changer après les premières déclarations ; confirmation du recalcul rétroactif, journal d’audit et invalidation du cache. Les points par bonus et le minimum de coéquipiers gardent leur verrouillage historique. Les nouvelles éditions démarrent à 1 par défaut ; les duplications conservent la fréquence de l’édition source après la migration 024. Tests SQL et JS de cohérence.

Migration 024 : duplication de la fréquence de groupe, empreinte de l’historique pour éviter de mélanger des pages après modification concurrente. Vérifier 022, 023 et 024 avant le déploiement.

## V0.6.2 — maintenance technique (DEV)
Actions checkout/setup-node v6, upload-pages-artifact v5 (upload-artifact v7), deploy-pages v5 ; runtime interne Node 24, compilation Node 22 inchangée. Vérification de l’artefact Pages également sur les PR, publication réservée à main, déploiements sérialisés et identifiants Git non persistés. Délais de lecture de 20 s pour les requêtes principales et profils, annulation des lectures de profil lors de la navigation, refus de pages contenant des identifiants en double. Aucune migration SQL supplémentaire (024 reste requise). Dépendances applicatives non modifiées.

## V0.6.3 — statistiques des profils (DEV)
Migration 025 après 024. Section repliable au-dessus des historiques, jours actifs sportifs et séries, meilleure semaine, progression des points bonus compris, semaines, volumes et points par sport, calendrier mensuel interactif. Même RPC et mêmes droits que participant_profile : agrégats de toute l’édition uniquement à offset 0, pas de nouvelle table ni nouvelle requête, pas de polling. Les pages suivantes conservent les agrégats et détectent les changements de l’historique sportif ou bonus. Les jours sans sport mais avec QR comptent pour les points et pas pour les séries. Série actuelle calculée jusqu’au dernier jour écoulé (hier accepté si aujourd’hui sans sport). Graphique échantillonné pour éditions très longues. Tests JS et SQL.

Graphique Points par semaine : toutes les semaines calendaires de l’édition sont présentes dès le début (première/dernière éventuellement partielles). Les semaines futures sont en pointillés, la semaine en cours est soulignée et les semaines écoulées sans points indiquent 0. Défilement horizontal pour les éditions longues. Date de fin prévue réutilisée depuis l’édition sélectionnée : aucune migration ni requête supplémentaire.

### Finalisation V0.6.3
Appliquer les migrations 025, 026, 027 et 028 dans cet ordre sur DEV puis PROD (après 024), avant la fusion. Elles remplacent la même RPC, sans nouvelle table. La dernière ajoute le meilleur ami et conserve le plafond de bonus, les optimisations et les statistiques. Le plafond est théorique pour l’édition entière; les QR désactivés déjà obtenus restent comptés. Les branches dev/version-* déclenchent les tests JS, TypeScript/Vite et PostgreSQL, sans déploiement Pages. Vérifier l’affichage des profils et les données réelles sur DEV avant publication.

## V0.6.4 — bonus et activités de groupe (DEV)
Migration 029 après 028. Les coéquipiers peuvent être déclarés sans bonus actif ou sans atteindre le minimum. Les règles de score restent indépendantes de la validation des coéquipiers; les anciens coéquipiers déjà déclarés restent conservables. Les paramètres points/minimum restent verrouillés dès qu’une activité est admissible au bonus courant; avant cela leur modification peut rendre des déclarations historiques admissibles. Appliquer sur DEV puis PROD avant fusion.

Migration 030 : bonus de régularité (jours actifs distincts par semaine, séries consécutives non chevauchantes) et objectifs sportifs collectifs hebdomadaires (tous les membres actuels d’une équipe d’au moins deux personnes, hors bonus). Attribution unique ou récurrente, dans la période configurée. Recalcul historique comme les autres bonus automatiques. Les bonus collectifs sont confirmés côté serveur après enregistrement, pas simulés dans l’aperçu individuel. Appliquer après 029 sur DEV puis PROD avant fusion.

Migration 031 : option d’affichage de la progression des bonus collectifs, indépendante de leur attribution. Les points sportifs par membre suivent la semaine sélectionnée et les dates du bonus, y compris les plafonds. Les données sont ajoutées à my_team_details, réservées à l’équipe du demandeur; aucun nouvel appel réseau participant. L’option est désactivée par défaut et modifiable sur les bonus existants. Appliquer après 030.

Migration 032 : affichage optionnel des bonus de séries consécutives dans les statistiques du profil. Progression à partir des dates sportives distinctes, limitée à la période du bonus; nombre de bonus déjà attribués fourni par participant_profile. Option désactivée par défaut. Appliquer après 031.

Correctifs V0.6.4 : validation locale des dates d’activité; fin des séries à la date réelle de Montréal même après clôture de l’édition; désactivation temporaire des boutons de configuration pendant l’actualisation; normalisation des points collectifs et fiabilisation des tests multi-bonus. Aucun changement de migration déjà publiée.

Migration 033 : calculs de bonus ciblés par participant/équipe, réutilisation des bonus et tags dans le profil, calcul des scores de l’équipe limité à ses membres, métadonnées seules pour les barèmes. Benchmark synthétique avec 500 participants. Appliquer après 032.

Migration 034 : matérialisation des étapes intermédiaires du calcul global des bonus, sélection préalable des activités ciblées et désactivation locale de la compilation JIT pour ce calcul. Benchmark étendu au classement à froid avec les trois types de bonus de progression. À appliquer après 033.

## V0.6.5 — Confidentialité
Appliquer 035 puis 036. Les profils sont réservés aux inscrits de l’édition; statistiques et bonus détaillés réservés à soi, à son équipe et aux administrateurs autorisés. Mon compte : export JSON et demande de suppression annulable. L’administration traite la demande via Supabase Authentication > Users (suppression définitive après vérification d’identité, projet et identifiant; retirer le rôle admin au préalable). Le trigger retire les références de coéquipier et expurge les détails d’audit contenant l’identifiant, ce qui peut recalculer les bonus. Les exports et sauvegardes nécessitent une procédure de conservation distincte. Compléter Administration > Confidentialité (nom public du responsable individuel, titre, courriel, régions, conservation) avant publication. Ne pas inventer ces valeurs. Référence CAI : https://www.cai.gouv.qc.ca/protection-renseignements-personnels/information-entreprises-privees/collecte-renseignements-personnels_entreprises/

Durcissement navigateur : CSP injectée uniquement au build, limite les scripts à l’origine et les connexions à l’URL Supabase configurée; styles inline maintenus pour les graphiques, iframe YouTube nocookie autorisée. Politique de référent no-referrer. Audit npm signalé en CI (non bloquant au départ), Dependabot hebdomadaire. À vérifier manuellement sur Supabase : Security Advisor, confirmation email, CAPTCHA/limites Auth, règles serveur des mots de passe, sauvegardes, restauration, région et rétention. Les RPC de lecture applicatives ne disposent pas encore d’un quota de requêtes par compte; ne pas assimiler les optimisations ou le cache à une protection anti-abus. Ne pas imposer de MFA administrateur à ce stade.

Migration 037 : modérateurs par édition (attribution via Administration > Utilisateurs). Gestion des paramètres, publication/clôture, équipes, activités, bonus, barèmes et exports de leurs seules éditions. Création, duplication et suppression définitive d’une édition, comptes, rôles, journal global, page générale et confidentialité restent réservés aux administrateurs. Les modérateurs ne deviennent pas administrateurs et n’obtiennent pas d’accès global aux profils. Appliquer après 036.

Le site est géré à titre individuel. Le champ SQL historique organization contient le nom public du responsable, sans supposer l’existence d’une organisation. Les modérateurs éventuels ne sont pas gestionnaires globaux du site.

038 : corrige le cas d’un participant sans équipe (autorisation statistique toujours booléenne), limite l’empreinte de pagination aux données autorisées, applique le masquage par défaut côté interface, réinitialise les données en cas de changement de droits, recharge les droits de gestion sur focus et toutes les minutes en administration visible, réinitialise l’espace admin lors d’un changement d’édition, et sécurise les formulaires en cas d’échec de chargement. Appliquer après 037, y compris si 035 à 037 sont déjà installées.

039 : contexte compte/permissions/éditions en un seul RPC, inscription/équipe en un RPC, instantané admin à calcul unique pour les scores et sans calcul de score pour les activités/barèmes, index de pagination des activités. Préserve admin_snapshot historique. Appliquer après 038 avant de déployer le frontend.

Compléments 039 : exports CSV par lots de 500 (sans COUNT répété), édition administrative réutilisée depuis le contexte du compte, pas de requête de page générale après chaque modification, chargement différé des composants AdminPanel et ParticipantProfile. La migration 039 est encore en DEV et doit être appliquée dans sa version finale.

040 : nom de compte dans Mon compte, nom facultatif propre à chaque inscription, réinitialisable depuis Profil. Les noms personnalisés sont utilisés dans les profils, classements, équipes, meilleurs amis, administration et exports de l’édition. Le nom du compte reste global; aucun score ni identifiant modifié. Appliquer après 039.

## V0.6.6 — Contact

Le champ public du responsable de la confidentialité s'appelle Contact. Il accepte un moyen de contact textuel (254 caractères maximum), sans exiger une adresse courriel. Le champ historique contact_email est conservé pour compatibilité et les valeurs déjà enregistrées ne sont pas supprimées. Appliquer 041 après 040 dans DEV puis PROD avant le déploiement. Modifier la valeur via Administration > Confidentialité pour remplacer un ancien courriel.

## V0.7.0 — Tableau de bord

042 : classement individuel et équipe, variations des points et des places par rapport aux activités datées jusqu'à hier (heure de Montréal), calcul partagé dans le cache de classement. Les données rétroactives et changements de composition/nom sont évalués avec l'état actuel : ce n'est pas un instantané historique de minuit. Pas de variation affichée pour les éditions fermées ou hors dates. Le détail hebdomadaire existant est déplacé dans Activités; seuls les sports pratiqués sont affichés, même si les points sont nuls. Appliquer 042 après 041 sur DEV puis PROD. Les succès et le fil d'équipe sont prévus dans les versions suivantes.

## V0.7.1 — Mes derniers succès

043 : trois derniers bonus effectivement attribués (groupe, QR, automatique et collectif), triés par date d'activité décroissante puis type et identifiant, comme le profil. Aucun nouveau mécanisme de récompense. Le RPC my_dashboard_summary renvoie aussi le total des bonus officiel pour l'accueil. Accès limité à l'inscription du compte actif; pas de données d'autres membres ni de nouvelle requête réseau. Les bonus sont recalculés selon les règles existantes, et peuvent disparaître après correction. Appliquer 043 après 042. Le fil d'équipe reste prévu en V0.7.2.

## V0.7.2 — Succès honorifiques

044 : Administration > Succès (administrateur et modérateurs affectés). Création, modification, activation et désactivation par édition. Nom, description, icône, dates, jours admissibles, sport éventuel, seuil et fréquence selon critère. Succès sans points, recalculés à partir des données actuelles. Un succès d’équipe exige que tous les membres actuels (au moins deux) atteignent le seuil dans la même période; une première activité ou série est unique, jours actifs hebdomadaires évalués par semaine. Les quotas sont attribués au jour de franchissement du quota hebdomadaire officiel, un par sport/semaine. Les points sportifs excluent les bonus. Les bonus sont comptés individuellement (groupe, QR, automatique). Accueil : trois derniers bonus ou succès, priorité aux distinctions en cas de date identique. Profil : distinctions séparées visibles selon les droits statistiques existants. Export JSON v3 inclut les succès calculés. Appliquer 044 après 043. Le fil d'équipe est reporté à V0.7.3.

045 : 45 pictogrammes (21 sportifs et 24 symboles) × 4 finitions, soit 180 combinaisons. Icônes historiques compatibles (neutres). Administration : suppression confirmée et auditée, limitée à l’édition modifiable. Profil : une case par succès actif, médaille grise si non obtenu, compteur pour les distinctions répétées; visibilité limitée comme les statistiques. Aucun effet sur les scores. Appliquer 045 après 044. Le numéro reste V0.7.2.

046 : ordre manuel des succès par édition, initialement alphabétique pour les succès existants. Flèches haut/bas dans Administration > Succès, nouveaux succès ajoutés à la fin, ordre conservé dans le profil (succès actifs uniquement). Le fil des succès récents conserve le tri chronologique. Réorganisation autorisée uniquement pour les gestionnaires des éditions modifiables, sans effet sur les points. Appliquer 046 après 045.

## V0.7.3 — Actualité

047 : remplace les derniers succès de l'accueil par les six dernières entrées de l'activité personnelle et de l'équipe actuelle (sports, bonus, challenges collectifs et distinctions). Une entrée par succès/bonus collectif. Horodatage de saisie immuable pour les nouvelles activités, laissé NULL pour les anciennes; QR : heure de validation. Les bonus/succès calculés conservent leur date d'obtention sans heure fictive (tri à minuit local pour les entrées sans heure). Tri sur la saisie pour les activités horodatées, date sportive conservée. Calcul des succès partagé en une passe pour l'équipe. Aucun fil historique paginé, aucune notification. Le profil reste inchangé. Export JSON v4 et politique de confidentialité adaptés. Appliquer 047 après 046.

À date et heure de tri identiques, les distinctions collectives puis individuelles précèdent les activités historiques sans heure.

## V0.7.4 — Compte et optimisation

048 : Mon compte > Mes événements (inscriptions propres, équipe, dates, statut, nom personnalisé), requête combinée avec la demande de suppression. L’accueil ne charge plus l’historique personnel, les barèmes et les règles automatiques en parallèle des données officielles; affiche un tiret si les scores ne sont pas disponibles. Bonus calculés une seule fois pour le fil, le total personnel et les critères de succès. Le profil utilise toujours le calcul officiel. Index des inscriptions par compte. Benchmark synthétique avant/après (500 participants, 10 000 activités, 100 équipes). Appliquer 048 après 047.

Le fil limite également la lecture des activités à six candidates par membre grâce à un index dédié, sans modifier les résultats. Le formulaire d’administration des succès conserve la liste lors des actualisations, ouvre et positionne le formulaire à la modification. Une réponse de renommage tardive ne modifie pas le membre de l’édition suivante.

049 : critère Pro des succès, compte les définitions ordinaires distinctes obtenues durant la période admissible (personnelles ou collectives), par personne; fréquence et jours configurables. Tous les membres doivent atteindre le seuil pour un succès collectif. Aucun succès de type Pro des succès ne contribue au compteur, donc aucune récursion. Recalcul rétroactif et sans points. Appliquer 049 après 048.

### Validation finale V0.7.4

QR générés via chargement dynamique de la bibliothèque ; SDK Supabase dans un fichier séparé pour le cache navigateur. L’ouverture d’une inscription depuis Mon compte revérifie les éditions accessibles. Les tests rejouent 045–049 dans l’ordre pour vérifier la réapplication des migrations concernées, puis les permissions et les résultats. 044 crée les tables initiales : ne pas rejouer cette migration si elle a déjà été appliquée. Appliquer toutes les migrations manquantes dans l’ordre, sans rejouer une ancienne version isolément. Ne pas fusionner avant sauvegarde et migrations PROD.

## V0.7.5 — Actualité

050 : dix entrées maximum, dont jusqu’à deux récompenses récentes (aujourd’hui et six jours précédents). Priorité de réservation à un succès individuel ou collectif, puis à la récompense restante la plus récente. Les places inutilisées reviennent aux autres entrées. L’ordre affiché reste chronologique, sans horodatage fictif. Appliquer après 049.

051 : cinq finitions de médailles supplémentaires (Saphir, Rubis, Émeraude, Améthyste, Quartz rose), adaptées aux deux thèmes, compatibles avec toutes les icônes. Appliquer après 050 ; les anciennes finitions restent valides.

052 : douze nouveaux symboles (goutte d’eau, flamme ardente, vagues, flocon, lever du soleil, lune, sablier, infini, empreintes, progression, poignée de main, énergie) compatibles avec les neuf finitions. Appliquer après 051.

## V0.8.0 - Équipes

053 : emblème d’équipe personnalisé à partir des symboles et couleurs des succès. Chaque membre de l’équipe peut le modifier si l’événement est ouvert; pas de rôle capitaine. Statistiques collectives, semaines prévues avec points sportifs et bonus, médailles d’équipe et répartition des points via my_team_details, sans RPC de lecture supplémentaire. En mode moyenne, le graphique hebdomadaire affiche la somme brute, explicitement indiquée. Les points officiels restent inchangés.

### V0.8.0 - navigation et répartition d’équipe (DEV)
Les semaines du graphique sont cliquables et synchronisées avec la semaine affichée. Les semaines futures sont repérées sans supprimer leurs colonnes. La répartition des points est disponible pour l’édition ou la semaine choisie, avec pourcentage de la somme des membres et accès au profil. Les avatars sont triés par nom pour conserver leur emplacement lorsqu’on change de semaine. Aucun changement de calcul ni migration supplémentaire après 053.

### V0.8.0 - bonus collectifs (DEV)
054 : nouveau type de bonus distinct des bonus de groupe et des succès. Administration > Bonus > Bonus collectifs. Au moins deux membres, chacun doit satisfaire le critère dans la même période (jour, semaine ou période configurée). Le bonus est crédité une fois à l’équipe à la date du dernier membre qualifié; en mode moyenne, il est ajouté après la moyenne. Points individuels inchangés, pas de récursion : seuls les points sportifs, bonus individuels et succès ordinaires alimentent les critères. Les critères de séries utilisent la meilleure série de la période, comme les succès. Les bonus et leur progression sont recalculés selon les activités et la composition actuelles de l’équipe; désactiver retire les points. Les cartes visibles sont présentées pour la semaine sélectionnée, les bonus uniques déjà obtenus restent visibles. Le graphique des membres et la répartition restent individuels; le graphique hebdomadaire collectif inclut les nouveaux points. Appliquer 054 après 053, y compris sur DEV. Les configurations anciennes ne changent pas. Tests SQL dédiés dans CI.

055 : participation minimale configurable pour les bonus collectifs : tous les membres (par défaut), au moins la moitié (arrondie vers le haut, minimum deux), ou nombre fixe (minimum deux). Le nombre requis est affiché dans les cartes; un seuil supérieur à la taille de l’équipe ne peut pas être atteint. Le bonus est daté du jour où le nombre requis de membres a rempli la condition, sans attendre les autres. Les bonus existants conservent la règle « tous ». Appliquer 055 après 054.

056 : critère « Nombre de membres dans l’équipe » pour les succès d’équipe et bonus collectifs, une fois sur la période, minimum deux. Aucune activité requise; la taille actuelle est recalculée à chaque lecture. Le bonus ignore la participation individuelle et est ajouté au score collectif uniquement. Les dates d’entrée sont enregistrées pour les nouvelles affiliations et les transferts; les affiliations préexistantes sont datées de leur première observation lors de la migration, sans prétendre connaître leur historique. La date de récompense est celle du Nième membre actuel, ou le premier jour admissible suivant dans la période; aucun rattrapage fictif avant la migration pour les équipes historiques. Appliquer 056 après 055.

057 : les succès d’équipe apparaissent immédiatement après les scores et les indicateurs d’activité. Le fil d’accueil affiche au maximum les six dernières activités et les deux derniers succès ou challenges collectifs (anciens bonus d’équipe et nouveaux bonus collectifs). Les bonus individuels restent dans les profils et les totaux, mais sont exclus du fil. Les deux quotas sont indépendants, sans remplissage ni limite de sept jours; l’ordre reste chronologique. Les nouveaux bonus collectifs affichent les points pour l’équipe, sans mention « / membre ». Appliquer 057 après 056.

## V0.8.1 - Classements (DEV)
058 : boutons Général, Hebdomadaire et Quotas, choix de la semaine et actualisation conservés. Emblèmes d’équipe sur podium et tableau. Positions calculées côté serveur avec départage identique à l’accueil (points, nom, identifiant ; quotas puis points). Évolution quotidienne générale depuis les activités/bonus datés avant aujourd’hui, et hebdomadaire uniquement pour la semaine actuelle à partir du mardi. Pas de variation historique ni de variation des quotas. Pas de snapshots historiques : les positions de la veille sont recalculées selon les données et équipes actuelles. Les points collectifs sont ajoutés après la somme ou la moyenne, y compris au calcul de la veille. La migration vide uniquement le cache de classement pour ajouter le nouveau champ de comparaison. Appliquer après 057. La section Répartition des points a été retirée de la page Équipe.

059 : profils d’équipe en lecture seule accessibles via les noms du podium ou du tableau des classements, pour les participants de l’édition et administrateurs globaux. Identité, membres et scores publics, statistiques agrégées, succès d’équipe, graphique hebdomadaire, bonus collectifs visibles obtenus. Aucun code d’invitation, détail des activités/bonus individuels ni progression privée n’est retourné. Le profil des membres utilise les permissions existantes. Appliquer après 058.

060 : audit V0.8.1. Les histogrammes hebdomadaires affichent désormais les scores officiels (en mode moyenne, diviser uniquement les points individuels, puis ajouter les bonus collectifs). Les intitulés des bonus collectifs masqués ne sont plus publiés dans le fil, mais leurs points restent acquis. Les cartes utilisent un seul calcul de progression pour déterminer les récompenses visibles. Le graphique de progression individuelle des membres charge son historique seulement à l’ouverture, puis utilise le rafraîchissement visible; l’accueil déduplique et mémorise son fil. Appliquer après 059.

V0.8.1 : filtres d’affichage Top 10 (par défaut), Autour de moi (5 places avant et après) et Tous, appliqués aux deux classements dans tous les modes de score. Positions absolues, podium inchangé, surlignage et rappel de la position du participant ou de son équipe. Sans position, le mode Autour de moi affiche le Top 10. Filtrage local, aucune requête ou migration supplémentaire.

Préparation du déploiement : [liste de contrôle 0.8.1](docs/release-0.8.1.md).

## V0.8.2 (DEV)
061 : options de création d’édition (21 barèmes, jusqu’à 16 succès personnels, jusqu’à 6 succès d’équipe), activées par défaut. Les événements existants ne changent pas. Les succès liés à un sport absent, une série trop longue ou un dimanche absent sont omis. Les nouveaux critères de succès permettent une quantité minimale sur une seule activité ou une activité de chacun des sports choisis dans la période; aucune modification des scores. Appliquer après 060.

## V0.8.3 (DEV)
062 : preset Équilibré (34 sports, un quota hebdomadaire par sport et 50 % au-delà sans plafond), preset Classique (les mêmes 34 sports, barèmes et quotas, 0 % au-delà), ou aucun barème. Préserve les identifiants des sports nécessaires aux succès et n’affecte aucune édition existante. Les valeurs sont une proposition ajustable, pas une équivalence physiologique validée. Appliquer après 061. Une séance ne doit être déclarée que dans une catégorie.

### Publication 0.8.3
Les migrations 061 et 062 sont réexécutables pour mettre à niveau une installation DEV antérieure. Exécuter 061 puis 062 après 060, sur le projet Supabase approprié et après sauvegarde. Les configurations des éditions déjà créées ne sont pas régénérées. Les tests de CI réappliquent les deux migrations. Le workflow Pages ne migre pas Supabase.

## V0.8.4 (DEV)
063 : jusqu’à 12 bonus personnels, 1 bonus de groupe (+10, 3 autres coéquipiers, 2 jours/semaine), 6 bonus collectifs; options indépendantes à la création. Les nouveaux critères sont configurables. Une activité de groupe pour Esprit de famille exige une déclaration personnelle avec au moins un coéquipier. Tous pour un exige une date commune, pas seulement la même semaine. Les bonus sont cumulables; les bonus collectifs ne comptent pas dans les scores individuels. Aucune modification des événements existants. Appliquer 063 après 062.

Préparation de la publication : [liste de contrôle 0.8.4](docs/release-0.8.4.md). La migration 063 est réexécutable et ne génère aucun bonus sur les éditions existantes. Les bonus automatiques peuvent être créés ou désactivés; les bonus collectifs peuvent aussi être modifiés. Les nouvelles conditions sont affichées aux participants, y compris les sports admissibles.

Le catalogue Barèmes présente maintenant les conditions détaillées et les bonus collectifs visibles; les raccourcis depuis Accueil et Activités pointent directement vers cette section. Réexécuter la dernière 063 si une version DEV antérieure a été installée.

## V0.8.5 (DEV)
Devise d’équipe (120 caractères), invitation par code, lien et QR local avec confirmation authentifiée; inscription et adhésion atomiques. Bilan d’équipe après clôture ou date de fin, calculé à partir des statistiques officielles; aucun stockage supplémentaire des scores. Appliquer 064 après 063. Les résultats restent recalculables par l’administration.

## V0.9.0 DEV
Catalogue multi-événements, accès public/privé indépendant de la visibilité, inscriptions ouvertes/fermées, invitations par lien/code/QR, contrôle PostgreSQL. Migration 065 après 064. Les événements existants restent publics et répertoriés. Les invitations d’équipe ne remplacent pas une invitation à un événement privé. Tests supplémentaires requis avant publication.

V0.9.0 : actualité rapide (6 activités et 2 récompenses), réactions, vue complète par événement avec filtres Tout / Mon équipe / Succès et pagination par curseur. Migration 066 après 065. La vue complète est chargée seulement à la demande, sans polling. Les réactions ne rapportent pas de points.

V0.9.0 : duplication complète via migration 067, en brouillon, sans activités ni participants; codes et jetons régénérés, dates adaptées. Les réactions sont incluses dans l’export de données personnel et supprimées avec l’inscription/l’activité/le compte.

## V0.9.3 DEV
Confidentialité des activités globale au compte et progression des succès. Appliquer les migrations manquantes 071, 072 puis 073 dans l’ordre, sur DEV avant PROD. La visibilité par défaut reste celle des participants de l’événement; les points, classements et succès obtenus sont indépendants du réglage. Voir [la note de version](docs/release-0.9.3.md). Le workflow ne migre pas Supabase.

## V0.9.4 DEV
Bilans sportifs privés (ma semaine, mon bilan d’événement terminé), classement officiel et agrégats collectifs. Migration 074 après 073, chargement à la demande, aucun polling ni changement de barème. Voir [la note de version](docs/release-0.9.4.md).

## V0.9.5 DEV
Administration organisateur : tableau de bord par période, participants, centre d’exports CSV, permissions de modération par événement et journal événementiel. Migration 076 après 075. Voir [note de version](docs/release-0.9.5.md).

## V0.9.6
Bibliothèque de modèles, création assistée, identité visuelle et contrôles du brouillon. Migration 077 après 076 (version finale du fichier requise). Le modèle Club sportif reprend la base multisport et peut être adapté dans le brouillon. Tous les modules de bonus restent disponibles.
La bibliothèque inclut aussi les modèles Endurance, Remise en forme, Par équipe et Découverte.

## V0.9.7
Infobulles des succès corrigées, édition et suppression des bonus QR, automatiques et collectifs. Appliquer [la migration 078](supabase/migrations/078_bonus_management.sql) après 077 avant publication. Voir [note de version](docs/release-0.9.7.md).

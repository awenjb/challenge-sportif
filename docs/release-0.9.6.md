# V0.9.6

Bibliothèque intégrée : multisport (configuration actuelle inchangée), classique, Club sportif (base multisport adaptable à chaque club), personnalisé (sans barèmes prédéfinis). Les modèles enregistrés sont des copies indépendantes de configuration, sans données de participants, équipes, activités, codes d’invitation ou anciens jetons QR. Le brouillon reste entièrement modifiable. Les modèles personnalisés peuvent être remplacés ou supprimés sans affecter les événements existants.

Assistant en cinq étapes : choix du modèle, informations, identité, fonctionnement, vérification, puis édition des barèmes et récompenses dans le brouillon. Tous les modules de bonus restent accessibles. Dix palettes prédéfinies, devise et emblème; couleurs fonctionnelles inchangées. Pas de téléversement de bannière ni couleurs libres à ce stade. Contrôles de base et avertissements sur les tailles d’équipe et dates; pas de preuve exhaustive de faisabilité des succès.

Migration 077 après 076. Publication bloquée tant que le schéma n’est pas à 77 et que le contrôle de la version finale de 077 n’est pas réussi. Vérifier visuellement l’interface avant déploiement.

L’aperçu des barèmes sur invitation n’est fourni que pour les événements publics dont la consultation est autorisée. Les modèles intégrés sont stables; le modèle Club sportif peut être adapté dans un brouillon puis enregistré comme modèle personnalisé. Un brouillon déjà créé n’est pas recréé si son ouverture échoue.

Modèles supplémentaires : Endurance (12 activités), Remise en forme (16 activités et régularité à 4 jours/semaine), Par équipe (34 sports, moyenne, taille maximale initiale 6 et bonus de coopération supplémentaire), Découverte (34 sports, bonus de diversité de 5 sports/semaine et succès de 12 sports sur la période). Les taux et quotas des sports retenus restent ceux du multisport. Les récompenses liées aux sports retirés sont adaptées par les contraintes et triggers existants. Toutes les catégories de bonus restent disponibles, sans nouveau moteur de bonus.

Identité étendue à toutes les vues de l’événement sélectionné, y compris administration, profils, classements, équipes et activités. En-tête avec emblème et devise, couleurs de navigation, boutons, titres, fonds et cartes adaptées aux modes clair et sombre. Le portail général et le compte gardent l’identité ZeChallenge; les cartes et invitations portent leur propre palette. Les couleurs sémantiques des activités, bonus, quotas, médailles et statuts restent distinctes.

Thèmes supplémentaires : ZeChallenge (original, par défaut pour les événements existants et le modèle multisport), Halloween (orange et violet sombre), Noël (vert sapin et rouge). Les deux thèmes saisonniers sont sélectionnables à tout moment, sans changement automatique de date. Aucun changement de barème ni de récompense.

Styles indépendants des palettes : Classique (par défaut), Signature (composition asymétrique, lignes d’eau, chiffres et positions de compétition), Chrono (tableau compact, chiffres monospace), Carnet (typographie éditoriale et journal de séances). Dix palettes, dont Signature bleu profond / glacier / or champagne. 40 combinaisons, avec aperçu dans l’assistant et les paramètres; aucun changement du moteur de calcul. Les styles et palettes sont copiés avec les modèles, et accessibles aux gestionnaires autorisés. Les médailles restent les mêmes. Les designs avancés réutilisent les données et composants existants, sans inventer de nouvelles statistiques. Migration 077 mise à jour, pas de migration supplémentaire.

Harmonisation de Signature : le nom du style reste dans le sélecteur, mais pas dans l’espace participant. La progression utilise un intitulé fonctionnel. Navigation horizontale, coins modérément arrondis, hiérarchie des chiffres plus équilibrée, motifs discrets, palette inchangée.

Chrono devient un tableau de compétition : rang dominant, motif de couloirs, navigation contrastée, chiffres monospace et écarts aux concurrents immédiats et à la tête sur les classements total/hebdomadaire. Écarts calculés à partir du classement complet déjà autorisé, sans requête supplémentaire, à égalité affichée comme telle, aucune simulation de direct. Les autres styles et les barèmes restent inchangés.

Carnet évolue vers un cahier d’activités ludique : quadrillage, lignes de cahier, onglets, calendrier à cases cochées (jours écoulés, non jours actifs), petits accents de ruban et tampons, journal de séances et médailles. Police manuscrite système si disponible, sans téléchargement de police ni animation. Les dix palettes et modes clair/sombre restent compatibles, aucun changement de points ou de données.

Logo ZeChallenge : tracé original inchangé, pivot horaire de 25° autour du centre du pictogramme, dans l’en-tête et l’écran de connexion. Favicon SVG assorti. Les éclairs fonctionnels (bonus, points, sports, succès) restent inchangés.

Contrôles de publication : chargement différé des modèles dans le formulaire d’enregistrement, synchronisation avec la configuration actuelle du modèle choisi, durée maximale validée côté interface, accents avancés cohérents avec la palette sélectionnée, vérification de la migration 077 finale en production. Appliquer le fichier 077 final même si une ancienne variante de cette migration a déjà été exécutée.

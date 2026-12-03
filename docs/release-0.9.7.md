# V0.9.7

Correction des infobulles de succès : positionnement dans la fenêtre plutôt que dans le bloc avec débordement masqué. Affichage au-dessus ou au-dessous du bouton, borné aux bords de l’écran, au survol, au clavier et au toucher. Aucun changement de schéma ni de barème.

Gestion des bonus : modification des activités QR et des bonus automatiques, suppression définitive des bonus QR, automatiques et collectifs avec confirmation. Les validations QR existantes gardent le montant initial lors d’une modification, mais sont supprimées avec le bonus si l’organisateur le supprime. Les bonus calculés sont réévalués. Permissions de récompenses et verrouillage des éditions clôturées conservés. Migration 078 obligatoire.

Vérification de publication : liste administrative des bonus automatiques dédiée aux gestionnaires autorisés (y compris les bonus désactivés, sans calcul des récompenses personnelles), protection des actions pendant l’actualisation. Tests du cache de classement et des permissions de modération sur un événement publié.

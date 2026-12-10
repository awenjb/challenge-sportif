# V0.9.14 — Mon bilan partageable

- Dans le bilan de fin d’édition existant, bouton Partager mon bilan et aperçu avant export.
- PNG carré 1080 × 1080 ou story 1080 × 1920, avec zone de sécurité verticale.
- Palette du thème enregistré, monogramme ZeChallenge, symbole du challenge et devise. Points, classement facultatif, activités, jours actifs, sports, succès et sport ayant généré le plus de points.
- Médailles obtenues (symboles, couleurs, noms) : jusqu’à 4 en carré et 8 en story, sélection personnalisable si nécessaire et compteur des autres succès.
- Nom masqué par défaut et modifiable; classement masquable. Avertissement avant partage d’un événement privé. Aucune donnée envoyée ou publication automatique.
- Rendu SVG vectoriel identique à l’aperçu, rasterisé dans le navigateur en PNG sans bibliothèque additionnelle. Aucun nouvel appel Supabase pour le partage; pas de stockage.
- Inclut le correctif des règlements vides de V0.9.13 (migration 084), pas de migration supplémentaire propre au bilan.
- La CI vérifie les données et dimensions, le build et les migrations. L’export PNG reste à tester dans les navigateurs réels.

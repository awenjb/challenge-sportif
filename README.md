# ZeChallenge sportif

ZeChallenge permet d’organiser des challenges sportifs : les participants déclarent leurs activités, gagnent des points et des succès, rejoignent une équipe et suivent les classements. Les organisateurs configurent les éditions, les barèmes, les bonus et les règlements.

- [Site en ligne](https://awenjb.github.io/challenge-sportif/)
- Version courante : voir [package.json](package.json).
- React 19, TypeScript, Vite ; Supabase (PostgreSQL et authentification) ; GitHub Pages.

Les événements de type **Programme d’entraînement** proposent un calendrier commun, une déclaration par séance, un suivi de l’assiduité et des échanges Excel. Ils sont indépendants du système de points des challenges classiques. Voir [le guide du programme](docs/programmes.md).

## Démarrer en local

Installer Node.js 22 (version utilisée par l’intégration continue) et Git.

~~~bash
git clone https://github.com/awenjb/challenge-sportif.git
cd challenge-sportif
npm ci
cp .env.example .env.local
npm run dev
~~~

Renseigner dans .env.local l’URL et la clé publique d’un projet **Supabase DEV**. Sans ces variables, le site affiche un aperçu sans authentification ni données réelles. Ne jamais utiliser une clé service_role, une clé secrète ou un mot de passe de base dans le navigateur.

## Commandes utiles

| Commande | Rôle |
| --- | --- |
| npm run dev | Serveur local (http://localhost:5173/) |
| npm test | Tests JavaScript |
| npm run build | Vérification TypeScript et compilation dans dist/ |
| npm run preview | Prévisualisation de la compilation |
| npm run format | Mise en forme uniforme du code |
| npm run format:check | Vérification de la mise en forme |

## Documentation

- [Installation et déploiement](docs/deploiement.md) : configuration Supabase, migrations, GitHub Pages et vérifications.
- [Maintenance du code](docs/maintenance.md) : architecture, fichiers à modifier, conventions et tests.
- [Courriels et authentification](docs/auth-email.md) : redirections et modèle de courriel.
- [Historique synthétique](CHANGELOG.md) : principales évolutions. Les détails historiques restent consultables dans Git.

**Important :** une publication frontend ne met pas à jour Supabase. Appliquer uniquement les migrations manquantes et vérifier leur compatibilité avant de fusionner sur main. Ne jamais exécuter les fixtures ou les tests SQL sur une base réelle.

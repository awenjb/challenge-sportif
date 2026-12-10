# V0.9.12 — maintenance Supabase

Rapports Advisor du 7 décembre 2026 : 123 avertissements de sécurité, 7 de performance (aucun ERROR).

- Migration 082 : les six politiques RLS signalées évaluent auth.uid() une fois par requête ; quatre gardes de compte actif sont également optimisées. Les conditions d'accès et rôles restent inchangés.
- Suppression de l'index dupliqué bonus_claims_challenge_user_day après comparaison de sa définition ; conservation de l'index bonus_claims_challenge_user_date.
- Retrait de l'accès RPC à 22 signatures historiques non utilisées par le front actuel. Les définitions restent disponibles aux appels internes privilégiés, notamment la création d'événement à partir d'un modèle.
- Limitation explicite des champs de la politique de confidentialité publique et vérification des droits anonymes et des search_path des fonctions exposées.
- Les trois RPC publiques (catalogue, accueil, confidentialité) et les RPC authentifiées réellement utilisées restent SECURITY DEFINER lorsqu'elles ont besoin d'accès à des données protégées. Leur exposition nécessite des contrôles d'accès internes et n'est pas en soi une preuve de faille. Une migration d'architecture plus large vers une API dédiée n'est pas réalisée ici.
- Le contrôle des mots de passe compromis est un paramètre Supabase Auth, disponible à partir du plan Pro : aucun changement de forfait ni de configuration Auth effectué. Sur Free, privilégier au minimum une longueur de 12 caractères et une politique de mots de passe robuste.
- Tests de permissions, RLS et non-régression intégrés à la CI. Appliquer 082 sur DEV, vérifier les rapports Advisor, puis seulement sur PROD avant publication de cette version. Les clients antérieurs qui utilisent une RPC retirée doivent être rechargés/mis à jour.
- Inclus : correction du cache du favicon Ze, préparée dans la branche précédente.

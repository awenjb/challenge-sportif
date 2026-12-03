# Configuration des courriels Supabase

Dans Authentication > URL Configuration :
- Site URL : https://awenjb.github.io/challenge-sportif/
- Redirect URLs : https://awenjb.github.io/challenge-sportif/ et https://awenjb.github.io/challenge-sportif/?** (autorise les paramètres d’invitation et auth sans ouvrir d’autre domaine). Vérifier la correspondance dans le tableau de bord.

Dans Authentication > Email Templates > Confirm signup, conserver la variable ConfirmationURL (ne pas remplacer par un chemin inexistant comme /auth/confirm). Optionnel : ajouter le code Token comme solution de secours, après publication du nouveau client.

Objet : Confirme ton adresse courriel - ZeChallenge sportif

```html
<h2>Bienvenue sur ZeChallenge sportif!</h2>
<p>Il reste une étape pour activer ton compte.</p>
<p><a href="{{ .ConfirmationURL }}" style="display:inline-block;background:#0b695d;color:white;padding:12px 22px;border-radius:8px;text-decoration:none;">Confirmer mon courriel</a></p>
<p>Si le lien ne fonctionne pas, utilise ce code dans la page de confirmation : <strong>{{ .Token }}</strong>.</p>
<p>Si tu n’as pas créé de compte, ignore ce courriel.</p>
```

Ne pas désactiver la confirmation. Vérifier que le SMTP ne réécrit pas les liens. Les liens sont à usage unique; certains filtres antispam peuvent les ouvrir automatiquement. Le code permet une alternative si encore valide. Les anciens liens expirés nécessitent un nouveau courriel. Vérifier aussi la réinitialisation du mot de passe et les invitations privées après confirmation.

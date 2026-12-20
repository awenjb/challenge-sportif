import { useState } from 'react'

type Question = { question: string; answer: string }
const questions: Record<'participants' | 'organisateurs', Question[]> = {
  participants: [
    {
      question: 'Comment rejoindre un challenge?',
      answer:
        'Depuis la page générale, choisis un événement public ou utilise le lien ou le code d’invitation transmis par ton organisateur. Connecte-toi puis confirme ton inscription.'
    },
    {
      question: 'Comment rejoindre ou créer une équipe?',
      answer:
        'Ouvre l’onglet Équipe dans ton challenge. Tu peux créer une équipe si les inscriptions le permettent, ou rejoindre une équipe existante avec son code, son lien ou son QR code.'
    },
    {
      question: 'Comment déclarer une activité?',
      answer:
        'Dans l’onglet Activités, choisis un sport, la date et la quantité dans l’unité demandée. Enregistre l’activité pour actualiser tes résultats. Tu peux modifier ou supprimer tes propres déclarations tant que l’édition le permet.'
    },
    {
      question: 'Comment suivre un programme d’entraînement?',
      answer:
        'Dans l’onglet Programme de ton événement, ouvre une séance du calendrier et déclare la quantité réalisée. Ton assiduité correspond à la moyenne des pourcentages réalisés sur les séances prévues jusqu’à aujourd’hui, plafonnés à 100 % par séance. Les jours de repos, séances annulées et séances futures ne comptent pas. Le classement peut être désactivé par le coach.'
    },
    {
      question: 'Comment sont calculés les points et les quotas?',
      answer:
        'Chaque événement a ses propres barèmes. Consulte l’onglet Barèmes pour connaître les unités par point, les quotas et les taux applicables après un quota. Les bonus peuvent s’ajouter aux points sportifs.'
    },
    {
      question: 'Quelle est la différence entre un bonus et un succès?',
      answer:
        'Un bonus ajoute des points selon un QR code ou des conditions définies par l’organisateur. Un succès récompense un accomplissement personnel ou collectif, sans nécessairement ajouter de points.'
    },
    {
      question: 'Comment sont calculés les classements par équipe?',
      answer:
        'Selon les paramètres de l’événement, le classement utilise la somme ou la moyenne des points des membres, avec les éventuels bonus collectifs. Les classements individuels et par équipe sont distincts.'
    },
    {
      question: 'Où consulter le règlement de mon challenge?',
      answer:
        'Ouvre le règlement depuis la présentation du challenge ou l’onglet Barèmes. Si le règlement n’a pas été renseigné, consulte les barèmes et les consignes communiquées par ton organisateur.'
    },
    {
      question: 'Qui peut voir mes activités?',
      answer:
        'Dans Mon compte, tu peux choisir la visibilité de tes activités : tous les participants autorisés, ton équipe ou seulement toi. Les résultats nécessaires au classement restent distincts de l’historique détaillé.'
    },
    {
      question: 'Que se passe-t-il à la fin du challenge?',
      answer:
        'Les nouvelles déclarations ne sont plus possibles lorsque le challenge est clôturé. Retrouve tes événements terminés depuis l’accueil général et consulte tes résultats et bilans.'
    },
    {
      question: 'Comment récupérer mes données ou demander la suppression de mon compte?',
      answer:
        'Ouvre Mon compte pour exporter tes données personnelles ou demander la suppression de ton compte.'
    }
  ],
  organisateurs: [
    {
      question: 'Comment créer un événement?',
      answer:
        'Avec un compte administrateur global, ouvre Gestion des événements puis Créer un événement. Choisis un modèle ou configure ton challenge; il est créé en brouillon avant publication.'
    },
    {
      question: 'Comment préparer ou importer un programme?',
      answer:
        'Crée un événement de type Programme d’entraînement. Dans Programme, ajoute tes séances, duplique une semaine ou télécharge le modèle Excel. Remplis la feuille Programme et importe le fichier .xlsx : vérifie l’aperçu puis confirme. Les identifiants présents dans un export servent à modifier les séances existantes; celles déjà déclarées sont verrouillées.'
    },
    {
      question: 'Comment personnaliser un challenge et son règlement?',
      answer:
        'Dans les paramètres de l’édition, modifie son identité, son logo, ses dates et son règlement facultatif. Le règlement peut contenir les consignes, les conditions de participation et les règles de fair-play.'
    },
    {
      question: 'Comment configurer les barèmes?',
      answer:
        'Avant publication, ouvre Barèmes pour choisir les sports, unités, taux, quotas et éventuels plafonds. Vérifie les paramètres avant de publier, car certains réglages sont ensuite verrouillés.'
    },
    {
      question: 'Comment ajouter des bonus et des succès?',
      answer:
        'Les onglets Bonus et Succès permettent de définir des récompenses automatiques, par QR code, de groupe ou collectives, avec leurs périodes et critères. Les options dépendent des permissions du compte.'
    },
    {
      question: 'Comment gérer la visibilité et les invitations?',
      answer:
        'Dans les paramètres, choisis un événement public ou privé, sa présence dans le catalogue, l’accès aux aperçus et l’ouverture des inscriptions. Un événement privé utilise un code ou lien d’invitation.'
    },
    {
      question: 'Comment répartir les droits de gestion?',
      answer:
        'L’administrateur du site gère les comptes dans Administration du site. Dans Gestion des événements, sélectionne un challenge puis Modérateurs pour attribuer ses droits : récompenses, barèmes, exports et clôture. Un modérateur n’a accès qu’aux événements qui lui sont confiés.'
    },
    {
      question: 'Comment consulter ou exporter les résultats?',
      answer:
        'Les outils de gestion des événements proposent une vue générale, la liste des participants et les exports selon tes permissions. Tu peux notamment exporter les activités, les bonus et les succès.'
    },
    {
      question: 'Comment terminer un challenge?',
      answer:
        'Dans les paramètres, un organisateur autorisé peut clôturer l’édition et l’archiver. Les participants conservent leurs résultats et leurs bilans, mais ne peuvent plus déclarer d’activités.'
    }
  ]
}
export default function HelpCenter({ onBack }: { onBack: () => void }) {
  const [audience, setAudience] = useState<'participants' | 'organisateurs'>('participants')
  return (
    <section className="privacy-page help-center">
      <button type="button" className="link" onClick={onBack}>
        ← Retour
      </button>
      <h1>Centre d’aide</h1>
      <p className="sub">Les réponses aux questions fréquentes sur ZeChallenge sportif.</p>
      <div className="help-tabs" role="group" aria-label="Catégorie de questions">
        <button
          type="button"
          className="outline"
          aria-pressed={audience === 'participants'}
          onClick={() => setAudience('participants')}
        >
          Participants
        </button>
        <button
          type="button"
          className="outline"
          aria-pressed={audience === 'organisateurs'}
          onClick={() => setAudience('organisateurs')}
        >
          Organisateurs
        </button>
      </div>
      <h2>Questions fréquentes : {audience}</h2>
      <div className="help-questions" key={audience}>
        {questions[audience].map((q) => (
          <details key={q.question}>
            <summary>{q.question}</summary>
            <p>{q.answer}</p>
          </details>
        ))}
      </div>
    </section>
  )
}

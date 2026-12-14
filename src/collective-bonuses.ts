export type CollectiveCriterion =
  | 'first_activity'
  | 'activity'
  | 'activity_count'
  | 'diversity'
  | 'weekly_days'
  | 'streak'
  | 'sport_points'
  | 'bonus_count'
  | 'quota_count'
  | 'success_count'
  | 'team_size'
  | 'group_activity'
  | 'same_day'
export type CollectiveParticipation = 'all' | 'half' | 'fixed'
export const collectiveParticipationLabels: Record<CollectiveParticipation, string> = {
  all: 'Tous les membres',
  half: 'Au moins la moitié',
  fixed: 'Nombre minimum de membres'
}
export function collectiveParticipationLabel(mode: CollectiveParticipation = 'all', minimum = 2) {
  return mode === 'fixed' ? 'Au moins ' + minimum + ' membres' : collectiveParticipationLabels[mode]
}
export type CollectiveFrequency = 'once' | 'daily' | 'weekly'
export type CollectiveCard = {
  id: string
  bucket: string
  title: string
  description: string
  criterion: CollectiveCriterion
  threshold: number
  points: number
  frequency: CollectiveFrequency
  starts_on: string
  ends_on: string
  weekdays: number[]
  sport: string | null
  unit: string | null
  earned_on: string | null
  participation_mode?: CollectiveParticipation
  minimum_members?: number
  required_members?: number
  team_size?: number
  achieved_count?: number
  members: {
    id: string
    name: string
    progress: number | null
    complete: boolean | null
    activity_hidden?: boolean
  }[]
}
export const collectiveCriteria: Record<CollectiveCriterion, string> = {
  first_activity: 'Première activité',
  activity: 'Quantité d’activité',
  activity_count: 'Nombre d’activités',
  diversity: 'Sports différents',
  weekly_days: 'Jours actifs dans la semaine',
  streak: 'Jours actifs consécutifs',
  sport_points: 'Points sportifs',
  bonus_count: 'Bonus individuels obtenus',
  quota_count: 'Quotas atteints',
  success_count: 'Succès différents (hors Pro des succès)',
  team_size: 'Nombre de membres dans l’équipe',
  group_activity: 'Activités avec des coéquipiers',
  same_day: 'Membres actifs le même jour'
}
export function collectiveCondition(
  criterion: CollectiveCriterion,
  threshold: number,
  sport?: string | null,
  unit?: string | null
) {
  const n = new Intl.NumberFormat('fr-CA', { maximumFractionDigits: 2 }).format(threshold)
  const suffix = sport ? ' (' + sport + ')' : ''
  switch (criterion) {
    case 'group_activity':
      return 'Déclarer ' + n + ' activité(s) avec au moins un coéquipier'
    case 'same_day':
      return 'Être actif le même jour que les autres membres requis'
    case 'team_size':
      return 'Avoir au moins ' + n + ' membres dans l’équipe'
    case 'first_activity':
      return 'Enregistrer une première activité' + suffix
    case 'activity':
      return sport ? n + ' ' + (unit ?? '') + ' de ' + sport : 'Réaliser ' + n + ' activité(s)'
    case 'activity_count':
      return 'Réaliser ' + n + ' activité(s)' + suffix
    case 'diversity':
      return 'Pratiquer ' + n + ' sport(s) différent(s)'
    case 'weekly_days':
      return 'Être actif ' + n + ' jour(s) dans la même semaine'
    case 'streak':
      return 'Être actif ' + n + ' jour(s) consécutif(s)'
    case 'sport_points':
      return 'Atteindre ' + n + ' points sportifs'
    case 'bonus_count':
      return 'Obtenir ' + n + ' bonus individuel(s)'
    case 'quota_count':
      return 'Atteindre ' + n + ' quota(s)'
    case 'success_count':
      return 'Obtenir ' + n + ' succès différents (hors Pro des succès)'
  }
}

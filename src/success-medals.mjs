export const generalIcons = Object.freeze({
  trophy: 'Trophée',
  star: 'Étoile',
  team: 'Équipe',
  activity: 'Activité',
  bolt: 'Éclair',
  check: 'Réussite',
  medal: 'Médaille',
  flame: 'Flamme',
  target: 'Cible',
  heart: 'Cœur',
  crown: 'Couronne',
  flag: 'Drapeau',
  shield: 'Bouclier',
  diamond: 'Diamant',
  clock: 'Chronomètre',
  calendar: 'Calendrier',
  sun: 'Soleil',
  mountain: 'Montagne',
  compass: 'Boussole',
  sparkles: 'Étincelles',
  gift: 'Cadeau',
  laurel: 'Lauriers',
  rocket: 'Fusée',
  finish: 'Drapeau à damier',
  droplet: 'Goutte d’eau',
  'flame-double': 'Flamme ardente',
  waves: 'Vagues',
  snowflake: 'Flocon',
  sunrise: 'Lever du soleil',
  moon: 'Lune',
  hourglass: 'Sablier',
  infinity: 'Infini',
  footprints: 'Empreintes',
  'trend-up': 'Progression',
  handshake: 'Poignée de main',
  battery: 'Énergie'
})
export const sportIcons = Object.freeze({
  'sport-bike': 'Vélo',
  'sport-run': 'Course',
  'sport-swim': 'Natation',
  'sport-walk': 'Marche',
  'sport-hike': 'Randonnée',
  'sport-row': 'Aviron',
  'sport-strength': 'Musculation',
  'sport-plank': 'Planche',
  'sport-squat': 'Squats',
  'sport-stretch': 'Étirements',
  'sport-climb': 'Escalade',
  'sport-yoga': 'Yoga',
  'sport-circuit': 'Circuit',
  'sport-skate': 'Patinage',
  'sport-ski': 'Ski',
  'sport-pushup': 'Pompes',
  'sport-lunge': 'Fentes',
  'sport-burpee': 'Burpees',
  'sport-light': 'Intensité faible',
  'sport-moderate': 'Intensité modérée',
  'sport-high': 'Intensité élevée'
})
export const finishes = Object.freeze({
  neutral: 'Neutre',
  bronze: 'Bronze',
  silver: 'Argent',
  gold: 'Or',
  sapphire: 'Saphir',
  ruby: 'Rubis',
  emerald: 'Émeraude',
  amethyst: 'Améthyste',
  'rose-quartz': 'Quartz rose'
})
export function decodeMedal(value) {
  const [raw, finish, ...extra] = String(value ?? '').split(':')
  const key = Object.hasOwn(generalIcons, raw) || Object.hasOwn(sportIcons, raw) ? raw : 'trophy'
  return { key, finish: !extra.length && Object.hasOwn(finishes, finish) ? finish : 'neutral' }
}
export function encodeMedal(key, finish) {
  const parsed = decodeMedal(key + ':' + finish)
  return parsed.key + ':' + parsed.finish
}
// One card per definition, even when its frequency gives multiple awards.
export function collectMedals(catalog, awards) {
  const byDefinition = new Map()
  for (const a of awards) {
    const id = a.id.slice(0, 36)
    const old = byDefinition.get(id)
    if (old) {
      old.count++
      if (a.activity_date > old.latest) old.latest = a.activity_date
    } else byDefinition.set(id, { count: 1, latest: a.activity_date })
  }
  return catalog.map((c) => ({
    ...c,
    count: byDefinition.get(c.id)?.count ?? 0,
    latest: byDefinition.get(c.id)?.latest ?? null
  }))
}

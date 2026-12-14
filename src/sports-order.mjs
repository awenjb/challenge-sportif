// Alphabetical French sport labels; generic intensity categories remain last.
function intensityRank(label) {
  const name = label
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim()
    .toLowerCase()
    .replace(/\s+/g, ' ')
  if (name === 'intensite faible') return 1
  if (name === 'intensite moderee') return 2
  if (name === 'intensite elevee') return 3
  return 0
}
export function orderSports(rows) {
  return [...rows].sort(
    (a, b) =>
      intensityRank(a.label) - intensityRank(b.label) ||
      (!intensityRank(a.label) ? a.label.localeCompare(b.label, 'fr', { sensitivity: 'base' }) : 0)
  )
}

export function sportKey(label) {
  const s = label
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
  if (/velo|cycl|bike/.test(s)) return 'bike'
  if (/patinage|patin|skating/.test(s)) return 'skate'
  if (/natation|\bnage\b|swim|plongeon/.test(s)) return 'swim'
  if (/aviron|rameur|rowing|kayak|canot/.test(s)) return 'row'
  if (/randonnee|hike|trek|raquette/.test(s)) return 'hike'
  if (/marche|walk/.test(s)) return 'walk'
  if (/course|running|jog/.test(s)) return 'run'
  if (/planche|plank|push.up|pompe/.test(s)) return 'plank'
  if (/squat|fente|burpee|lunge/.test(s)) return 'squat'
  if (/escalade|climb/.test(s)) return 'climb'
  if (/yoga|pilates/.test(s)) return 'yoga'
  if (/etirement|stretch/.test(s)) return 'stretch'
  if (/circuit|corde a sauter|arts martiaux/.test(s)) return 'circuit'
  if (/\bski|skiing/.test(s)) return 'ski'
  if (/muscu|force|halter|strength/.test(s)) return 'strength'
  if (/hockey/.test(s)) return 'hockey'
  if (/tennis|badminton/.test(s)) return 'racket'
  if (/soccer|basketball|volleyball/.test(s)) return 'ball'
  if (/danse/.test(s)) return 'dance'
  if (/intensite|cardio/.test(s)) return 'bolt'
  return 'activity'
}

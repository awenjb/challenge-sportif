import {weekStart} from './scoring.mjs'
export function groupBonus(rows,points,minMembers){
 if(!(points>0))return 0;
 return new Set(rows.filter(a=>(a.group_member_ids?.length??0)>=minMembers).map(a=>weekStart(a.activity_date))).size*Number(points)
}
export function intensityDescription(label){
 const s=label.normalize('NFD').replace(/[\u0300-\u036f]/g,'').trim().toLowerCase()
 if(s==='intensite faible')return 'Effort léger : respiration presque normale, conversation et chant faciles (ex. mobilité douce, marche tranquille).'
 if(s==='intensite moderee')return 'Effort soutenu : respiration plus rapide, tu peux parler mais difficilement chanter (ex. danse active, vélo tranquille).'
 if(s==='intensite elevee')return 'Effort intense : respiration forte, seulement quelques mots possibles avant de reprendre ton souffle (ex. intervalles, circuit intense).'
 return ''
}

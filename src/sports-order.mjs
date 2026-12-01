// Keep the configured order for sports; intensity categories always come last.
function intensityRank(label){
 const name=label.normalize('NFD').replace(/[\u0300-\u036f]/g,'').trim().toLowerCase().replace(/\s+/g,' ');
 if(name==='intensite faible')return 1;
 if(name==='intensite moderee')return 2;
 if(name==='intensite elevee')return 3;
 return 0;
}
export function orderSports(rows){return [...rows].sort((a,b)=>intensityRank(a.label)-intensityRank(b.label))}

// Shared, deterministic data and layout helpers. All exports stay in the browser.
const palettes={
 original:['#12374a','#175c59','#c0e1de'],
 forest:['#153f37','#246456','#a6dfb5'],
 ocean:['#193e68','#24557e','#8bd6ff'],
 volcano:['#79392c','#823c2b','#ffc18a'],
 aurora:['#49376f','#594184','#d8b8ff'],
 eclipse:['#252b34','#465260','#eac978'],
 boreal:['#20565c','#28636b','#a5e4e7'],
 halloween:['#30213e','#49304b','#ffb36b'],
 christmas:['#184b37','#26563d','#ffd6ce'],
 signature:['#12334d','#28516f','#a7c8df'],
 rowing:['#142e47','#22506e','#b4d9ef']
}
export function recapSharePalette(theme){
 const [background,end,accent]=Object.hasOwn(palettes,theme)?palettes[theme]:palettes.original
 return {background,end,accent}
}
export function recapShareLayout(format){
 return format==='story'
  ? {width:1080,height:1920,header:220,label:345,title:407,date:532,name:568,hero:610,heroH:250,metrics:890,metricH:175,favorite:1295,favoriteH:190,footer:1554}
  : {width:1080,height:1080,header:54,label:150,title:209,date:320,name:352,hero:375,heroH:165,metrics:557,metricH:110,favorite:815,favoriteH:126,footer:1000}
}
const fmt=new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2})
export function recapShareNumber(value){
 const n=Number(value)
 return fmt.format(Number.isFinite(n)?n:0)
}
export function recapShareRank(rank,count){
 if(rank==null||!Number.isFinite(Number(rank))||Number(rank)<1||Number(count)<1)return ''
 return (Number(rank)===1?'1er':recapShareNumber(rank)+'e')+' sur '+recapShareNumber(count)+' participant'+(Number(count)===1?'':'s')
}
export function recapShareFavorite(sports){
 return [...(sports??[])].filter(s=>Number(s.activities)>0).sort((a,b)=>Number(b.points)-Number(a.points)||Number(b.activities)-Number(a.activities)||String(a.label).localeCompare(String(b.label),'fr'))[0]??null
}
// Break long titles on word boundaries; hard-wrap words when needed.
// At most two lines; the SVG also constrains width when a line is very wide.
export function recapShareLines(value,limit=31,maxLines=2){
 const chars=Array.from(String(value??'').replace(/\s+/g,' ').trim())
 const lines=[]
 while(chars.length&&lines.length<maxLines){
  if(chars.length<=limit){lines.push(chars.join(''));break}
  if(lines.length===maxLines-1){lines.push(chars.slice(0,limit-1).join('').trimEnd()+'…');break}
  const breakpoint=chars.slice(0,limit+1).lastIndexOf(' ')
  const cut=breakpoint>limit/2?breakpoint:limit
  lines.push(chars.splice(0,cut).join('').trim())
  while(chars[0]===' ')chars.shift()
 }
 return lines.length?lines:['']
}
export function recapShareFilename(event,format){
 const slug=String(event??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,70)||'challenge'
 return 'zechallenge-bilan-'+slug+'-'+(format==='story'?'story':'carre')+'.png'
}

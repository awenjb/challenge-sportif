import {weekStart} from './scoring.mjs'
export function automaticBonusRows(activities,rules){
 const output=[];
 for(const r of rules){
  if(!r.enabled)continue;
  if(r.criterion==='team_points'){for(const row of r.earned_team_rows??[])output.push({...row,points:Number(row.points)});continue;}
  const quantities=new Map();
  for(const a of activities){
   if(a.activity_date<r.starts_on||a.activity_date>r.ends_on||(r.rule_id&&a.rule_id!==r.rule_id))continue;
   const day=new Date(a.activity_date+'T00:00:00Z').getUTCDay()||7;
   if(!r.weekdays.includes(day))continue;
   quantities.set(a.activity_date,(quantities.get(a.activity_date)??0)+(r.rule_id?Number(a.quantity):1));
  }
  let dates=[...quantities].filter(([,q])=>q+1e-9>=Number(r.min_quantity)).map(([d])=>d).sort();
  if(r.criterion==='weekly_days'){
   const weeks=new Map();dates=dates.filter(d=>{const w=weekStart(d),n=(weeks.get(w)??0)+1;weeks.set(w,n);return n===Number(r.threshold)});
  }else if(r.criterion==='streak'){
   let last=-Infinity,n=0;dates=dates.filter(d=>{const day=Date.parse(d+'T00:00:00Z');n=day-last===86400000?n+1:1;last=day;return n%Number(r.threshold)===0});
  }
  for(const d of r.frequency==='once'?dates.slice(0,1):dates)output.push({id:r.id+'-'+d,activity_date:d,title:r.title,points:Number(r.points)});
 }
 return output.sort((a,b)=>b.activity_date.localeCompare(a.activity_date)||a.id.localeCompare(b.id));
}

import {useEffect,useMemo,useState} from 'react'
import {relativeFeedTime} from './feed-time.mjs'
import {Glyph,SportIcon} from './ui'
import {Medal} from './SuccessMedal'
export type FeedEntry={id:string;kind:'activity'|'bonus'|'team_bonus'|'collective_bonus'|'honor'|'team_honor';user_id:string|null;team_id:string|null;actor:string;label:string;activity_date:string;occurred_at:string|null;quantity:number|null;unit:string|null;points:number|null;icon:string|null}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export default function ActivityFeed({rows,userId,loading,error,onRetry,onProfile,onTeam}:{rows:FeedEntry[]|undefined;userId:string;loading:boolean;error:boolean;onRetry:()=>void;onProfile:(id:string)=>void;onTeam:()=>void}){
 const [now,Now]=useState(Date.now)
 // Enforce both limits independently, also with a response from the previous schema.
 const entries=useMemo(()=>{
  const seen=new Set<string>();let activities=0,rewards=0
  return (rows??[]).filter(e=>{
   if(seen.has(e.id))return false
   if(e.kind==='activity'){if(activities>=6)return false;activities++}
   else if(['honor','team_honor','team_bonus','collective_bonus'].includes(e.kind)){if(rewards>=2)return false;rewards++}
   else return false
   seen.add(e.id);return true
  })
 },[rows])
 useEffect(()=>{const update=()=>Now(Date.now());const timer=window.setInterval(update,30000);document.addEventListener('visibilitychange',update);return()=>{window.clearInterval(timer);document.removeEventListener('visibilitychange',update)}},[])
 return <section className="activity-feed"><h2 className="section-title section-title-green"><Glyph name="activity"/>Actualité</h2>
 {error?<p role="status" className="sub">Impossible de charger l’actualité. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:loading?<p role="status" className="sub">Chargement de l’actualité…</p>:rows===undefined?<p className="sub">L’actualité sera disponible après la mise à jour.</p>:!entries.length?<p className="sub">Rien de nouveau pour l’instant.</p>:<ul className="success-list">{entries.map(e=>{
  const activity=e.kind==='activity',honor=e.kind==='honor'||e.kind==='team_honor',team=!!e.team_id
  return <li key={e.id} className="success-row feed-row">
   {honor?<Medal icon={e.icon??'trophy'} size={42}/>:<span className={'feed-icon'+(activity?' feed-sport':' feed-bonus')}>{activity?<SportIcon label={e.label}/>:<Glyph name={team||e.icon==='team'?'team':'bolt'} size={22}/>}</span>}
   <div className="success-detail">
    <strong>{team?<button type="button" className="link" onClick={onTeam}>{e.actor}</button>:e.user_id?<button type="button" className="link" onClick={()=>onProfile(e.user_id!)}>{e.user_id===userId?'Toi':e.actor}</button>:e.actor}</strong>
    <span>{activity?e.label+' · '+fmt(Number(e.quantity))+' '+(e.unit??''):e.label}</span>
    <small>{activity?'Activité':honor?(team?'Succès d’équipe':'Succès personnel'):(team?'Challenge collectif réussi':'Bonus obtenu')} · {relativeFeedTime(e.occurred_at,e.activity_date,now)}</small>
   </div>
   {!activity&&<strong className="success-points">{honor?'Obtenu':e.points!=null?'+'+fmt(Number(e.points))+' pts'+(e.kind==='team_bonus'?' / membre':''):'Réussi'}</strong>}
  </li>
 })}</ul>}
 </section>
}

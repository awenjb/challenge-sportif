import {Glyph,SportIcon} from './ui'
import {Medal} from './SuccessMedal'
export type FeedEntry={id:string;kind:'activity'|'bonus'|'team_bonus'|'honor'|'team_honor';user_id:string|null;team_id:string|null;actor:string;label:string;activity_date:string;occurred_at:string|null;quantity:number|null;unit:string|null;points:number|null;icon:string|null}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const dateOnly=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))
const timestamp=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'short',hour:'2-digit',minute:'2-digit',hourCycle:'h23',timeZone:'America/Toronto'}).format(new Date(d))
const localDay=(d:string)=>{const p=new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(d));return ['year','month','day'].map(k=>p.find(x=>x.type===k)?.value).join('-')}
export default function ActivityFeed({rows,userId,loading,error,onRetry,onProfile,onTeam}:{rows:FeedEntry[]|undefined;userId:string;loading:boolean;error:boolean;onRetry:()=>void;onProfile:(id:string)=>void;onTeam:()=>void}){
 return <section className="activity-feed"><h2 className="section-title section-title-green"><Glyph name="activity"/>Actualité</h2>
 {error?<p role="status" className="sub">Actualité indisponible. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:loading?<p role="status" className="sub">Chargement de l’actualité…</p>:rows===undefined?<p className="sub">L’actualité sera disponible après la mise à jour.</p>:!rows.length?<p className="sub">Aucune actualité pour le moment.</p>:<ul className="success-list">{rows.slice(0,6).map(e=>{
  const activity=e.kind==='activity',honor=e.kind==='honor'||e.kind==='team_honor',team=!!e.team_id
  return <li key={e.id} className="success-row feed-row">
   {honor?<Medal icon={e.icon??'trophy'} size={42}/>:<span className={'feed-icon'+(activity?' feed-sport':' feed-bonus')}>{activity?<SportIcon label={e.label}/>:<Glyph name={team||e.icon==='team'?'team':'bolt'} size={22}/>}</span>}
   <div className="success-detail">
    <strong>{team?<button type="button" className="link" onClick={onTeam}>{e.actor}</button>:e.user_id?<button type="button" className="link" onClick={()=>onProfile(e.user_id!)}>{e.user_id===userId?'Toi':e.actor}</button>:e.actor}</strong>
    <span>{activity?e.label+' · '+fmt(Number(e.quantity))+' '+(e.unit??''):e.label}</span>
    <small>{activity?'Activité':honor?(team?'Succès d’équipe':'Succès personnel'):(team?'Challenge collectif réussi':'Bonus obtenu')}{e.occurred_at?(activity?' · Saisi le ':' · Validé le ')+timestamp(e.occurred_at):' · '+dateOnly(e.activity_date)}</small>
    {activity&&e.occurred_at&&e.activity_date!==localDay(e.occurred_at)&&<small>Activité du {dateOnly(e.activity_date)}</small>}
   </div>
   {!activity&&<strong className="success-points">{honor?'Obtenu':e.points!=null?'+'+fmt(Number(e.points))+' pts'+(team?' / membre':''):'Réussi'}</strong>}
  </li>
 })}</ul>}
 </section>
}

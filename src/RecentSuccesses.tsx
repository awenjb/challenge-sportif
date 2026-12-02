import {useState} from 'react'
import {Glyph} from './ui'
import {Medal} from './SuccessMedal'
import {collectMedals} from './success-medals.mjs'

export type Success={id:string;activity_date:string;label:string;points:number;kind:'group'|'qr'|'automatic'}
export type Honor={id:string;activity_date:string;label:string;description:string;scope:'personal'|'team';icon:string}
export type SuccessCatalog={id:string;label:string;description:string;scope:'personal'|'team';icon:string;frequency:'once'|'daily'|'weekly';starts_on:string;ends_on:string}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const formatDate=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))

export default function RecentSuccesses({rows,honors,onProfile,loading,error,onRetry}:{rows:Success[]|undefined;honors?:Honor[];onProfile:()=>void;loading:boolean;error:boolean;onRetry:()=>void}){
 const items=[...(honors??[]).map(h=>({...h,kind:'honor' as const})),...(rows??[])].sort((a,b)=>b.activity_date.localeCompare(a.activity_date)||(a.kind==='honor'?0:1)-(b.kind==='honor'?0:1)||a.id.localeCompare(b.id)).slice(0,3)
 return <section className="recent-successes">
  <div className="section-heading"><h2 className="section-title section-title-gold"><Glyph name="trophy"/>Mes derniers succès</h2><button type="button" className="link" onClick={onProfile}>Mon profil</button></div>
  {error?<p role="status" className="sub">Succès indisponibles. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:loading?<p role="status" className="sub">Chargement des succès…</p>:rows===undefined?<p className="sub">Les succès seront disponibles après la mise à jour de l’édition.</p>:items.length?<ul className="success-list">{items.map(b=><li className="success-row" key={b.kind+'|'+b.id}>
   {b.kind==='honor'?<Medal icon={b.icon} size={42}/>:<span className="achievement-icon"><Glyph name={b.kind==='group'?'team':b.kind==='qr'?'bolt':'trophy'} size={22}/></span>}
   <div className="success-detail"><strong>{b.label}</strong><small>{b.kind==='honor'?(b.scope==='team'?'Succès d’équipe':'Succès personnel'):b.kind==='group'?'Groupe':b.kind==='qr'?'Activité bonus':'Bonus automatique'} · <time dateTime={b.activity_date}>{formatDate(b.activity_date)}</time></small></div>
   {b.kind==='honor'?<span className="success-points" title={b.description}>Obtenu</span>:<strong className="success-points">+{fmt(Number(b.points))} pts</strong>}
  </li>)}</ul>:<p className="sub">Aucun succès pour le moment. Tes distinctions et bonus obtenus apparaîtront ici.</p>}
 </section>
}

export function HonorList({rows,catalog}:{rows:Honor[];catalog:SuccessCatalog[]}){
 const items=collectMedals(catalog,rows),earned=items.filter(h=>h.count>0).length
 const [open,Open]=useState<string|null>(null)
 return <div className="profile-successes"><div className="section-heading"><h3 className="profile-subtitle reward-subtitle"><Glyph name="trophy"/> Succès</h3><strong>{earned} / {items.length} obtenus</strong></div>
 {items.length?<ul className="medal-collection">{items.map(h=><li key={h.id} className={'medal-slot'+(h.count?'':' medal-slot-locked')}>
  <button type="button" className="medal-info-trigger" aria-label={h.label} aria-describedby={'medal-info-'+h.id} onClick={()=>Open(old=>old===h.id?null:h.id)} onBlur={()=>Open(old=>old===h.id?null:old)} onKeyDown={e=>{if(e.key==='Escape'){Open(null);e.currentTarget.blur()}}}><Medal icon={h.icon} earned={h.count>0} size={64} showTitle={false}/></button>
  <div id={'medal-info-'+h.id} role="tooltip" className={'medal-tooltip'+(open===h.id?' is-open':'')}>
   <strong>{h.label}</strong><small>{h.scope==='team'?'Succès d’équipe':'Succès personnel'}</small>
   <span className="medal-slot-status">{h.count>0?<><Glyph name="check" size={13}/> Obtenu{h.count>1?' ×'+h.count:''}</>:'Non obtenu'}</span>
   {h.description&&<small className="medal-description">{h.description}</small>}
   {h.latest&&<small><time dateTime={h.latest}>{formatDate(h.latest)}</time></small>}
  </div>
  <strong>{h.label}</strong>
 </li>)}</ul>:<p className="sub">Aucun succès configuré pour cet événement.</p>}</div>
}

import {Glyph} from './ui'

export type Success={id:string;activity_date:string;label:string;points:number;kind:'group'|'qr'|'automatic'}
export type Honor={id:string;activity_date:string;label:string;description:string;scope:'personal'|'team';icon:'trophy'|'star'|'team'|'activity'|'bolt'|'check'}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const formatDate=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))

export default function RecentSuccesses({rows,honors,onProfile,loading,error,onRetry}:{rows:Success[]|undefined;honors?:Honor[];onProfile:()=>void;loading:boolean;error:boolean;onRetry:()=>void}){
 const items=[...(honors??[]).map(h=>({...h,kind:'honor' as const})),...(rows??[])].sort((a,b)=>b.activity_date.localeCompare(a.activity_date)||(a.kind==='honor'?0:1)-(b.kind==='honor'?0:1)||a.id.localeCompare(b.id)).slice(0,3)
 return <section className="recent-successes">
  <div className="section-heading"><h2 className="section-title section-title-gold"><Glyph name="trophy"/>Mes derniers succès</h2><button type="button" className="link" onClick={onProfile}>Mon profil</button></div>
  {error?<p role="status" className="sub">Succès indisponibles. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:loading?<p role="status" className="sub">Chargement des succès…</p>:rows===undefined?<p className="sub">Les succès seront disponibles après la mise à jour de l’édition.</p>:items.length?<ul className="success-list">{items.map(b=><li className="success-row" key={b.kind+'|'+b.id}>
   <span className="achievement-icon"><Glyph name={b.kind==='honor'?b.icon:b.kind==='group'?'team':b.kind==='qr'?'bolt':'trophy'} size={22}/></span>
   <div className="success-detail"><strong>{b.label}</strong><small>{b.kind==='honor'?(b.scope==='team'?'Succès d’équipe':'Succès personnel'):b.kind==='group'?'Groupe':b.kind==='qr'?'Activité bonus':'Bonus automatique'} · <time dateTime={b.activity_date}>{formatDate(b.activity_date)}</time></small></div>
   {b.kind==='honor'?<span className="success-points" title={b.description}>Obtenu</span>:<strong className="success-points">+{fmt(Number(b.points))} pts</strong>}
  </li>)}</ul>:<p className="sub">Aucun succès pour le moment. Tes distinctions et bonus obtenus apparaîtront ici.</p>}
 </section>
}

export function HonorList({rows}:{rows:Honor[]}){
 return <div className="profile-bonus"><h3 className="profile-subtitle reward-subtitle"><Glyph name="trophy"/> Succès ({rows.length})</h3>{rows.length?<ul className="success-list">{rows.map(h=><li className="success-row" key={h.id}><span className="achievement-icon"><Glyph name={h.icon} size={22}/></span><div className="success-detail"><strong>{h.label}</strong><small>{h.scope==='team'?'Succès d’équipe':'Succès personnel'} · {formatDate(h.activity_date)}</small>{h.description&&<small>{h.description}</small>}</div><span className="success-points">Obtenu</span></li>)}</ul>:<p>Aucun succès honorifique obtenu.</p>}</div>
}

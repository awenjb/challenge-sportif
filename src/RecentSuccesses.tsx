import {Glyph} from './ui'

export type Success={id:string;activity_date:string;label:string;points:number;kind:'group'|'qr'|'automatic'}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const formatDate=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))

export default function RecentSuccesses({rows,onProfile,loading,error,onRetry}:{rows:Success[]|undefined;onProfile:()=>void;loading:boolean;error:boolean;onRetry:()=>void}){
 return <section className="recent-successes">
  <div className="section-heading"><h2 className="section-title section-title-gold"><Glyph name="trophy"/>Mes derniers succès</h2><button type="button" className="link" onClick={onProfile}>Mon profil</button></div>
  {error?<p role="status" className="sub">Succès indisponibles. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:loading?<p role="status" className="sub">Chargement des succès…</p>:rows===undefined?<p className="sub">Les succès seront disponibles après la mise à jour de l’édition.</p>:rows.length?<ul className="success-list">{rows.map(b=><li className="success-row" key={b.kind+'|'+b.id}>
   <span className="achievement-icon"><Glyph name={b.kind==='group'?'team':b.kind==='qr'?'bolt':'trophy'} size={22}/></span>
   <div className="success-detail"><strong>{b.label}</strong><small>{b.kind==='group'?'Groupe':b.kind==='qr'?'Activité bonus':'Bonus automatique'} · <time dateTime={b.activity_date}>{formatDate(b.activity_date)}</time></small></div>
   <strong className="success-points">+{fmt(Number(b.points))} pts</strong>
  </li>)}</ul>:<p className="sub">Aucun succès pour le moment. Tes bonus obtenus apparaîtront ici.</p>}
 </section>
}

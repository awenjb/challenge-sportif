import {useState} from 'react'
import {Glyph} from './ui'
import {Medal} from './SuccessMedal'
import {collectMedals} from './success-medals.mjs'

export type Honor={id:string;activity_date:string;label:string;description:string;scope:'personal'|'team';icon:string}
export type SuccessCatalog={id:string;label:string;description:string;scope:'personal'|'team';icon:string;frequency:'once'|'daily'|'weekly';starts_on:string;ends_on:string}
const formatDate=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))

export function HonorList({rows,catalog,title='Succès'}:{rows:Honor[];catalog:SuccessCatalog[];title?:string}){
 const items=collectMedals(catalog,rows),earned=items.filter(h=>h.count>0).length
 const [open,Open]=useState<string|null>(null)
 return <div className="profile-successes"><div className="section-heading"><h3 className="profile-subtitle reward-subtitle"><Glyph name="trophy"/> {title}</h3><strong>{earned} / {items.length} obtenus</strong></div>
 {items.length?<ul className="medal-collection">{items.map(h=><li key={h.id} className={'medal-slot'+(h.count?'':' medal-slot-locked')}>
  <button type="button" className="medal-info-trigger" aria-label={h.label} aria-describedby={'medal-info-'+h.id} onClick={()=>Open(old=>old===h.id?null:h.id)} onBlur={()=>Open(old=>old===h.id?null:old)} onKeyDown={e=>{if(e.key==='Escape'){Open(null);e.currentTarget.blur()}}}><Medal icon={h.icon} earned={h.count>0} size={64} showTitle={false}/></button>
  <div id={'medal-info-'+h.id} role="tooltip" className={'medal-tooltip'+(open===h.id?' is-open':'')}>
   <strong>{h.label}</strong><small>{h.scope==='team'?'Succès d’équipe':'Succès personnel'}</small>
   <span className="medal-slot-status">{h.count>0?<><Glyph name="check" size={13}/> Obtenu{h.count>1?' ×'+h.count:''}</>:'Non obtenu'}</span>
   {h.description&&<small className="medal-description">{h.description}</small>}
   {h.latest&&<small><time dateTime={h.latest}>{formatDate(h.latest)}</time></small>}
  </div>
  <strong>{h.label}</strong>
 </li>)}</ul>:<p className="sub">Pas encore de succès pour cet événement.</p>}</div>
}

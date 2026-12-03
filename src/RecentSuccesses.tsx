import {useState} from 'react'
import {Glyph,Progress} from './ui'
import {Medal} from './SuccessMedal'
import {collectMedals} from './success-medals.mjs'

export type Honor={id:string;activity_date:string;label:string;description:string;scope:'personal'|'team';icon:string}
export type SuccessCatalog={id:string;label:string;description:string;scope:'personal'|'team';icon:string;frequency:'once'|'daily'|'weekly';starts_on:string;ends_on:string}
const formatDate=(d:string)=>new Intl.DateTimeFormat('fr-CA',{day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(d+'T12:00:00Z'))

export type SuccessProgress={value:number;target:number;kind:'criterion'|'members'}
export function HonorList({rows,catalog,title='Succès',progress,own=true}:{rows:Honor[];catalog:SuccessCatalog[];title?:string;progress?:Record<string,SuccessProgress>|null;own?:boolean}){
 const all=collectMedals(catalog,rows),items=own?all:all.filter(h=>h.count>0),earned=items.filter(h=>h.count>0).length
 const started=(id:string)=>Number(progress?.[id]?.value??0)>0
 const upcoming=items.filter(h=>!h.count&&started(h.id)).sort((a,b)=>(progress![b.id].value/progress![b.id].target)-(progress![a.id].value/progress![a.id].target)).slice(0,3)
 const medals=items
 const [open,Open]=useState<string|null>(null)
 return <details className="profile-statistics profile-successes" open><summary className="profile-statistics-title profile-successes-title"><Glyph name="trophy" size={21}/><strong>{title}</strong><small className="profile-successes-count">{own?earned+' / '+items.length:earned} obtenus</small><span aria-hidden="true">⌄</span></summary><div className="profile-statistics-body profile-successes-body">
 {medals.length?<ul className="medal-collection">{medals.map(h=><li key={h.id} className={'medal-slot'+(h.count?'':' medal-slot-locked')}>
  <button type="button" className="medal-info-trigger" aria-label={h.label} aria-describedby={'medal-info-'+h.id} onClick={()=>Open(old=>old===h.id?null:h.id)} onBlur={()=>Open(old=>old===h.id?null:old)} onKeyDown={e=>{if(e.key==='Escape'){Open(null);e.currentTarget.blur()}}}><Medal icon={h.icon} earned={h.count>0} size={64} showTitle={false}/></button>
  <div id={'medal-info-'+h.id} role="tooltip" className={'medal-tooltip'+(open===h.id?' is-open':'')}>
   <strong>{h.label}</strong><small>{h.scope==='team'?'Succès d’équipe':'Succès personnel'}</small>
   <span className="medal-slot-status">{h.count>0?<><Glyph name="check" size={13}/> Obtenu{h.count>1?' ×'+h.count:''}</>:'Non obtenu'}</span>
   {h.description&&<small className="medal-description">{h.description}</small>}
   {h.latest&&<small><time dateTime={h.latest}>{formatDate(h.latest)}</time></small>}
  </div>
  <strong>{h.label}</strong>
 </li>)}</ul>:<p className="sub">{upcoming.length?'Aucun succès obtenu pour le moment.':'Pas encore de succès pour cet événement.'}</p>}{own&&upcoming.length>0&&<div className="success-progress-list"><h4>Succès à obtenir</h4>{upcoming.map(h=>{const p=progress![h.id];return <div className="success-progress-row" key={h.id}><Medal icon={h.icon} earned={false} size={48} showTitle={false}/><div><strong>{h.label}</strong>{h.description&&<small>{h.description}</small>}<Progress value={p.value} limit={p.target} label={h.label}/><small>{new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(p.value)} / {p.target}{p.kind==='members'?' membres':''}</small></div></div>})}</div>}</div></details>
}

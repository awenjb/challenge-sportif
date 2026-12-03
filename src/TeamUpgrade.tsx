import {useState} from 'react'
import {Medal,MedalPicker} from './SuccessMedal'
import {HonorList} from './RecentSuccesses'
import type {TeamDetails} from './ui'

const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export function TeamIdentity({team,editable,disabled,onSave}:{team:{name:string;members:number;emblem?:string};editable:boolean;disabled:boolean;onSave:(emblem:string)=>void}){
 const [editing,E]=useState(false),[icon,I]=useState(team.emblem??'team:neutral')
 return <div className="team-identity"><div className="team-identity-head"><Medal icon={team.emblem??'team:neutral'} size={72}/><div><h3>{team.name}</h3><small>{team.members} membre{team.members!==1?'s':''}</small></div>{editable&&<button className="team-emblem-edit" type="button" disabled={disabled} aria-expanded={editing} aria-label={editing?'Annuler la modification':'Modifier l’emblème'} title={editing?'Annuler':'Modifier l’emblème'} onClick={()=>{I(team.emblem??'team:neutral');E(v=>!v)}}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{editing?<path d="m6 6 12 12M18 6 6 18"/>:<><path d="m15 5 4 4M4 20l5-1L20 8a2.8 2.8 0 0 0-4-4L5 15z"/></>}</svg></button>}</div>{editing&&editable&&<div className="team-identity-editor"><MedalPicker value={icon} onChange={I} disabled={disabled}/><button type="button" disabled={disabled||icon===(team.emblem??'team:neutral')} onClick={()=>onSave(icon)}>Enregistrer l’emblème</button><small>Tous les membres peuvent modifier l’emblème de leur équipe.</small></div>}</div>
}
export function TeamCollective({details}:{details:TeamDetails}){
 const weeks=details.weekly_totals??[],max=Math.max(1,...weeks.map(w=>Number(w.sport_points)+Number(w.bonus_points))),sum=details.members.reduce((s,m)=>s+Number(m.points),0)
 return <div className="team-collective">
 {details.activity_count!=null&&<div className="team-collective-metrics">{[[details.activity_count,'Activités'],[details.active_days??0,'Jours actifs'],[details.sports_count??0,'Sports']].map(([n,label])=><div key={label}><strong>{fmt(Number(n))}</strong><small>{label}</small></div>)}</div>}
 {weeks.length>0&&<section className="team-stat-block"><h3>Points par semaine</h3>{details.mode==='average'&&<small>Somme des points de tous les membres, avant calcul de la moyenne.</small>}<div className="team-week-scroll"><div className="team-week-bars" style={{minWidth:Math.max(0,weeks.length*50)}}>{weeks.map((w,i)=>{const sport=Number(w.sport_points),bonus=Number(w.bonus_points);return <div className="team-week-column" key={w.week} title={w.week+' - '+fmt(sport)+' pts activités, '+fmt(bonus)+' pts bonus'}><small>{fmt(sport+bonus)}</small><div className="team-week-track"><div className="team-week-bonus" style={{height:bonus/max*100+'%'}}/><div className="team-week-sport" style={{height:sport/max*100+'%'}}/></div><small>S{i+1}</small></div>})}</div></div><div className="team-week-legend"><span><i className="team-week-sport"/>Activités</span><span><i className="team-week-bonus"/>Bonus</span></div></section>}
 {details.honors&&details.success_catalog&&<HonorList title="Succès d’équipe" rows={details.honors} catalog={details.success_catalog}/>}
 <section className="team-stat-block"><h3>Répartition des points</h3>{details.members.map(m=><div className="team-contribution" key={m.id}><div><span>{m.name}</span><strong>{fmt(Number(m.points))} pts</strong></div><div className="progress-track"><div className="progress-fill" style={{width:(sum>0?Math.max(0,Math.min(100,Number(m.points)/sum*100)):0)+'%'}}/></div></div>)}</section>
 </div>
}

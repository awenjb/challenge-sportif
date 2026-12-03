import {useState} from 'react'
import {Medal,MedalPicker} from './SuccessMedal'
import {HonorList} from './RecentSuccesses'
import CollectiveBonusPanel from './CollectiveBonusPanel'
import {initials,Progress} from './ui'
import {teamWeekRows,teamContributions} from './team-statistics.mjs'
import {addDays} from './profile-statistics.mjs'
import type {TeamDetails} from './ui'

const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export function TeamIdentity({team,editable,disabled,onSave,members,onProfile}:{team:{name:string;members:number;emblem?:string};editable:boolean;disabled:boolean;onSave:(emblem:string)=>void;members:TeamDetails['members'];onProfile:(id:string)=>void}){
 const [editing,E]=useState(false),[icon,I]=useState(team.emblem??'team:neutral')
 return <div className="team-identity"><div className="team-identity-head"><Medal icon={team.emblem??'team:neutral'} size={72}/><div><h3>{team.name}</h3><small>{team.members} membre{team.members!==1?'s':''}</small></div>{editable&&<button className="team-emblem-edit" type="button" disabled={disabled} aria-expanded={editing} aria-label={editing?'Annuler la modification':'Modifier l’emblème'} title={editing?'Annuler':'Modifier l’emblème'} onClick={()=>{I(team.emblem??'team:neutral');E(v=>!v)}}><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{editing?<path d="m6 6 12 12M18 6 6 18"/>:<><path d="m15 5 4 4M4 20l5-1L20 8a2.8 2.8 0 0 0-4-4L5 15z"/></>}</svg></button>}</div>{members.length>0&&<div className="team-identity-avatars" role="group" aria-label="Membres de l’équipe">{[...members].sort((a,b)=>a.name.localeCompare(b.name,'fr-CA')||a.id.localeCompare(b.id)).map(member=><button key={member.id} type="button" className="team-avatar team-avatar-link" title={member.name} aria-label={'Voir le profil de '+member.name} onClick={()=>onProfile(member.id)}>{initials(member.name)}</button>)}</div>}{editing&&editable&&<div className="team-identity-editor"><MedalPicker value={icon} onChange={I} disabled={disabled}/><button type="button" disabled={disabled||icon===(team.emblem??'team:neutral')} onClick={()=>onSave(icon)}>Enregistrer l’emblème</button><small>Tous les membres peuvent modifier l’emblème de leur équipe.</small></div>}</div>
}
const shortDate=(d:string)=>d.slice(8,10)+'/'+d.slice(5,7)
export function TeamCollective({details,week,currentWeek,onWeek,onProfile}:{details:TeamDetails;week:string;currentWeek:string;onWeek:(week:string)=>void;onProfile:(id:string)=>void}){
 const [period,Period]=useState<'week'|'edition'>('edition')
 const weeks=teamWeekRows(details.weekly_totals??[],currentWeek)
 const max=Math.max(1,...weeks.map(w=>w.points))
 const members=teamContributions(details.members,period)
 const hasPoints=members.some(m=>m.score>0)
 return <div className="team-collective">
 {details.activity_count!=null&&<div className="team-collective-metrics">{[[details.activity_count,'Activités'],[details.active_days??0,'Jours actifs'],[details.sports_count??0,'Sports']].map(([n,label])=><div key={label}><strong>{fmt(Number(n))}</strong><small>{label}</small></div>)}</div>}
 {weeks.length>0&&<section className="team-stat-block">
  <h3>Points par semaine</h3>
  {details.mode==='average'&&<small>Somme des points des membres avant calcul de la moyenne, bonus collectifs compris.</small>}
  <p className="sub">Choisis une semaine pour afficher les résultats de l’équipe.</p>
  <div className="team-week-scroll" tabIndex={0} role="region" aria-label="Semaines du challenge">
   <div className="team-week-bars" style={{minWidth:Math.max(0,weeks.length*58)}}>
    {weeks.map(w=>{
     const description='Semaine '+w.index+', du '+w.week+' au '+addDays(w.week,6)+' : '+(w.future?'à venir':fmt(w.points)+' pts, activités : '+fmt(w.sportPoints)+', bonus : '+fmt(w.bonusPoints))
     return <button type="button" key={w.week} className={'team-week-column'+(w.future?' future':'')+(w.current?' current':'')} aria-pressed={w.week===week} aria-label={description} title={description} onClick={()=>onWeek(w.week)}>
      <strong>{w.future?'-':fmt(w.points)}</strong>
      <span className="team-week-track"><span className="team-week-bonus" style={{height:Math.max(0,w.bonusPoints/max*100)+'%'}}/><span className="team-week-sport" style={{height:Math.max(0,w.sportPoints/max*100)+'%'}}/></span>
      <small>Sem. {w.index}</small><small>{shortDate(w.week)}</small>
     </button>
    })}
   </div>
  </div>
  <div className="team-week-legend"><span><i className="team-week-sport"/>Activités</span><span><i className="team-week-bonus"/>Bonus</span></div>
 </section>}
 <CollectiveBonusPanel cards={details.collective_bonuses??[]} total={Number(details.collective_bonus_points??0)} weekly={Number(details.collective_weekly_points??0)} onProfile={onProfile}/>
 {details.honors&&details.success_catalog&&<HonorList title="Succès d’équipe" rows={details.honors} catalog={details.success_catalog}/>}
 <section className="team-stat-block">
  <h3>Répartition des points</h3>
  {Number(details.collective_bonus_points??0)>0&&<small>Points des membres uniquement, sans les bonus collectifs.</small>}
  <div className="team-contribution-tabs" role="group" aria-label="Période de la répartition">
   <button type="button" className="outline" aria-pressed={period==='edition'} onClick={()=>Period('edition')}>Édition</button>
   <button type="button" className="outline" aria-pressed={period==='week'} onClick={()=>Period('week')}>Semaine affichée</button>
  </div>
  {!hasPoints&&<p className="sub">Aucun point pour cette période.</p>}
  {members.map(m=><div className="team-contribution" key={m.id}>
   <div><button type="button" className="link profile-link" onClick={()=>onProfile(m.id)}>{m.name}</button><strong>{fmt(m.score)} pts <small>({fmt(m.share)} %)</small></strong></div>
   <Progress value={m.share} limit={100} label={'Part des points de '+m.name}/>
  </div>)}
 </section>
 </div>
}

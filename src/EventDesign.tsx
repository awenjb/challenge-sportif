import {eventProgress} from './portal-utils.mjs'
import type {EventCard} from './EventPortal'
export const eventStyles=[
 ['standard','Classique','L’interface habituelle de ZeChallenge.'],
 ['signature','Signature','Carnet de compétition, lignes d’eau et chiffres imposants.'],
 ['chrono','Chrono','Tableau de compétition, chiffres de chronométrage, couloirs et écarts au classement.'],
 ['journal','Carnet','Présentation éditoriale, lignes fines et esprit journal d’entraînement.']
] as const
export function EventStyleHeader({event,today}:{event:EventCard;today:string}){
 const style=event.visual_style??'standard'
 if(style==='standard')return null
 const progress=eventProgress(event,today)
 const label=style==='signature'?'Progression du challenge':style==='chrono'?'Course au classement':eventStyles.find(x=>x[0]===style)?.[1]
 return <div className="event-style-header"><div className="event-style-header-line"><strong>{label}</strong><span>{event.status==='draft'?'Brouillon':progress?.finished?'Événement terminé':!progress||progress.day===0?'À venir':'Jour '+progress.day+' / '+progress.total}</span></div>{style==='chrono'&&progress&&event.status==='published'&&!progress.finished&&progress.day>0&&<small className="chrono-remaining">{progress.total-progress.day===0?'Dernier jour':(progress.total-progress.day)+' jour'+(progress.total-progress.day===1?'':'s')+' après aujourd’hui'}</small>}{progress&&event.status!=='draft'&&<div className="event-style-day-track" role="progressbar" aria-label="Progression de la période" aria-valuemin={0} aria-valuemax={progress.total} aria-valuenow={progress.day}>{Array.from({length:Math.min(progress.total,40)},(_,i)=>{const threshold=Math.ceil((i+1)*progress.total/Math.min(progress.total,40));return <span key={i} className={threshold<=progress.day?'elapsed':''}/>})}</div>}</div>
}

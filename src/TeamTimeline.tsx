import {useEffect,useId,useState} from 'react'
import {db} from './supabase'
import {readWithTimeout} from './read-timeout.mjs'
import {startVisibleRefresh} from './visible-refresh.mjs'
import TeamChart from './TeamChart'
import type {Timeline} from './site-utils.mjs'

export default function TeamTimeline({cid,teamId}:{cid:string;teamId:string}){
 const [expanded,Expand]=useState(false),[data,D]=useState<Timeline|null>(null),[loading,L]=useState(false),[error,E]=useState(''),[reload,R]=useState(0)
 const id=useId()
 useEffect(()=>{
  if(!expanded)return
  const controller=new AbortController()
  async function refresh(){
   L(true);E('')
   try{
    if(!db)throw Error('Supabase non configuré')
    const {data,error}=await readWithTimeout(db.rpc('my_team_timeline',{p_challenge:cid}),20000,controller.signal)
    if(error)throw error
    if(!data||data.team_id!==teamId)throw Error('Progression de l’équipe non accessible.')
    if(!controller.signal.aborted)D(data as Timeline)
   }catch(e){if(!controller.signal.aborted){D(null);E(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}}
   finally{if(!controller.signal.aborted)L(false)}
  }
  const stop=startVisibleRefresh({document,window,refresh})
  return()=>{stop();controller.abort()}
 },[cid,teamId,expanded,reload])
 return <div className="team-chart">
  <div className="section-heading team-section-heading"><h3>Évolution des points des membres</h3><button type="button" className="link" aria-expanded={expanded} aria-controls={id} onClick={()=>Expand(v=>!v)}>{expanded?'Masquer le graphique':'Afficher le graphique'}</button></div>
  <div id={id} hidden={!expanded}>{expanded&&(error?<p role="alert" className="admin-error">{error} <button type="button" className="link" onClick={()=>R(v=>v+1)}>Réessayer</button></p>:data?<TeamChart timeline={data}/>:<p role="status">{loading?'Chargement de la progression…':'Chargement de la progression…'}</p>)}</div>
 </div>
}

import {lazy,Suspense,useEffect,useId,useState} from 'react'
import {db} from './supabase'
import {readWithTimeout} from './read-timeout.mjs'
import {startVisibleRefresh,screenRefreshInterval} from './visible-refresh.mjs'
const TeamChart=lazy(()=>import('./TeamChart'))
import type {Timeline} from './site-utils.mjs'

export default function TeamTimeline({cid,teamId,finished=false}:{cid:string;teamId:string;finished?:boolean}){
 const [expanded,Expand]=useState(false),[data,D]=useState<Timeline|null>(null),[error,E]=useState(''),[reload,R]=useState(0)
 const id=useId()
 useEffect(()=>{
  if(!expanded)return
  const controller=new AbortController()
  async function refresh(){
   E('')
   try{
    if(!db)throw Error('Supabase non configuré')
    const {data,error}=await readWithTimeout(db.rpc('my_team_timeline',{p_challenge:cid}),20000,controller.signal)
    if(error)throw error
    if(!data||data.team_id!==teamId)throw Error('Progression de l’équipe non accessible.')
    if(!controller.signal.aborted)D(data as Timeline)
   }catch(e){if(!controller.signal.aborted){D(null);E(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}}
  }
  const stop=startVisibleRefresh({document,window,refresh,interval:screenRefreshInterval('Timeline',finished)})
  return()=>{stop();controller.abort()}
 },[cid,teamId,expanded,reload,finished])
 return <div className="team-chart">
  <div className="section-heading team-section-heading"><h3>Évolution des points des membres</h3><button type="button" className="link" aria-expanded={expanded} aria-controls={id} onClick={()=>Expand(v=>!v)}>{expanded?'Masquer le graphique':'Afficher le graphique'}</button></div>
  <div id={id} hidden={!expanded}>{expanded&&error&&<p role="alert" className="admin-error">{error} <button type="button" className="link" onClick={()=>R(v=>v+1)}>Réessayer</button></p>}{data?<Suspense fallback={<p role="status">Chargement de la progression…</p>}><TeamChart timeline={data}/></Suspense>:expanded&&!error&&<p role="status">Chargement de la progression…</p>}</div>
 </div>
}

import {useEffect,useMemo,useState,useRef} from 'react'
import {relativeFeedTime} from './feed-time.mjs'
import {Glyph,SportIcon} from './ui'
import {Medal} from './SuccessMedal'
import {db} from './supabase'
import {readWithTimeout} from './read-timeout.mjs'
type Reaction='flame'|'clap'|'strength'
type Reactions={flame:number;clap:number;strength:number;mine:Reaction|null}
export type FeedEntry={id:string;kind:'activity'|'bonus'|'team_bonus'|'collective_bonus'|'honor'|'team_honor';user_id:string|null;team_id:string|null;actor:string;label:string;activity_date:string;occurred_at:string|null;quantity:number|null;unit:string|null;points:number|null;icon:string|null;reactions?:Reactions}
type Cursor={at:string;id:string}
type Page={rows:FeedEntry[];next:Cursor|null}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const err=(e:unknown)=>e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e)
const reactionOptions:{key:Reaction;emoji:string;label:string}[]=[{key:'flame',emoji:'🔥',label:'En feu'},{key:'clap',emoji:'👏',label:'Bravo'},{key:'strength',emoji:'💪',label:'Force'}]
export default function ActivityFeed({cid,rows,userId,loading,error,onRetry,onProfile,onTeam,revision,archived=false}:{cid:string;rows:FeedEntry[]|undefined;userId:string;loading:boolean;error:boolean;onRetry:()=>void;onProfile:(id:string)=>void;onTeam:(id:string)=>void;revision:number;archived?:boolean}){
 const [now,Now]=useState(Date.now),[expanded,Expand]=useState(false),[filter,Filter]=useState('all'),[items,Items]=useState<FeedEntry[]>([]),[cursor,CursorState]=useState<Cursor|null>(null),[pending,Pending]=useState(false),[fault,Fault]=useState(''),[retry,Retry]=useState(0),[overrides,Overrides]=useState<Record<string,Reactions>>({}),[reacting,Reacting]=useState<string[]>([])
 const request=useRef<AbortController|null>(null),writeLock=useRef(new Set<string>()),writeVersion=useRef(0),lastWrite=useRef(new Map<string,number>())
 const [loadedFilter,LoadedFilter]=useState('')
 const entries=useMemo(()=>{
  if(expanded)return loadedFilter===filter?items:[]
  const seen=new Set<string>();let activities=0,rewards=0
  return (rows??[]).filter(e=>{if(seen.has(e.id))return false;if(e.kind==='activity'){if(activities>=6)return false;activities++}else if(['honor','team_honor','team_bonus','collective_bonus'].includes(e.kind)){if(rewards>=2)return false;rewards++}else return false;seen.add(e.id);return true})
 },[rows,expanded,items,loadedFilter,filter])
 useEffect(()=>{const update=()=>{if(!document.hidden)Now(Date.now())};const timer=window.setInterval(update,30000);document.addEventListener('visibilitychange',update);return()=>{window.clearInterval(timer);document.removeEventListener('visibilitychange',update)}},[])
 useEffect(()=>{if(!expanded)Overrides(old=>Object.fromEntries(Object.entries(old).filter(([id])=>writeLock.current.has(id)||!rows?.some(e=>e.id===id))))},[rows,expanded])
 async function load(after:Cursor|null){if(!db)return;request.current?.abort();const c=new AbortController();request.current=c;const version=writeVersion.current;Pending(true);Fault('');try{const {data,error}=await readWithTimeout(db.rpc('event_feed_page',{p_challenge:cid,p_filter:filter,p_before:after?.at??null,p_before_id:after?.id??null,p_limit:12}),20000,c.signal);if(error)throw error;if(c.signal.aborted)return;const page=data as Page;Overrides(old=>({...old,...Object.fromEntries(page.rows.filter(x=>x.reactions&&!writeLock.current.has(x.id)&&(lastWrite.current.get(x.id)??0)<=version).map(x=>[x.id,x.reactions!]))}));Items(old=>{const seen=new Set(after?old.map(x=>x.id):[]);const unique=page.rows.filter(x=>{if(seen.has(x.id))return false;seen.add(x.id);return true});return after?[...old,...unique]:unique});LoadedFilter(filter);CursorState(page.next)}catch(e){if(!c.signal.aborted)Fault(err(e))}finally{if(!c.signal.aborted)Pending(false)}}
 useEffect(()=>{if(!expanded){request.current?.abort();Pending(false);Fault('');return}Items([]);CursorState(null);void load(null);return()=>request.current?.abort()},[expanded,filter,cid,revision,retry])
 async function react(e:FeedEntry,key:Reaction){if(!db||archived||writeLock.current.has(e.id))return;const state=overrides[e.id]??e.reactions;writeLock.current.add(e.id);lastWrite.current.set(e.id,++writeVersion.current);Reacting(old=>[...old,e.id]);Fault('');try{const {data,error}=await db.rpc('set_feed_reaction',{p_challenge:cid,p_entry:e.id,p_reaction:state?.mine===key?null:key});if(error)throw error;lastWrite.current.set(e.id,++writeVersion.current);Overrides(old=>({...old,[e.id]:data as Reactions}))}catch(e){Fault(err(e))}finally{writeLock.current.delete(e.id);Reacting(old=>old.filter(x=>x!==e.id))}}
 const isLoading=expanded?(pending&&!entries.length)||(!fault&&loadedFilter!==filter):loading
 return <section className="activity-feed"><div className="section-heading"><h2 className="section-title section-title-green"><Glyph name="activity"/>Actualité</h2><button type="button" className="link" onClick={()=>Expand(v=>!v)}>{expanded?'Vue rapide':'Toute l’actualité'}</button></div>
 {expanded&&<div className="feed-filters" role="group" aria-label="Filtrer l’actualité">{[['all','Tout'],['team','Mon équipe'],['success','Succès']].map(([value,label])=><button type="button" key={value} className={filter===value?'selected':'outline'} aria-pressed={filter===value} onClick={()=>Filter(value)}>{label}</button>)}<button type="button" className="link" onClick={()=>Retry(v=>v+1)} disabled={pending}>Actualiser</button></div>}
 {fault&&<p role="alert" className="admin-error">{fault} {expanded&&<button className="link" onClick={()=>Retry(v=>v+1)}>Réessayer</button>}</p>}
 {!expanded&&error?<p role="status" className="sub">Impossible de charger l’actualité. <button type="button" className="link" onClick={onRetry}>Réessayer</button></p>:isLoading?<p role="status" className="sub">Chargement de l’actualité…</p>:!expanded&&rows===undefined?<p className="sub">L’actualité sera disponible après la mise à jour.</p>:!entries.length?<p className="sub">Rien de nouveau pour l’instant.</p>:<ul className="success-list">{entries.map(e=>{
  const activity=e.kind==='activity',honor=e.kind==='honor'||e.kind==='team_honor',team=!!e.team_id,reactions=overrides[e.id]??e.reactions
  return <li key={e.id} className="success-row feed-row social-feed-row">
   {honor?<Medal icon={e.icon??'trophy'} size={42}/>:<span className={'feed-icon'+(activity?' feed-sport':' feed-bonus')}>{activity?<SportIcon label={e.label}/>:<Glyph name={team||e.icon==='team'?'team':'bolt'} size={22}/>}</span>}
   <div className="success-detail"><strong>{team?<button type="button" className="link" onClick={()=>onTeam(e.team_id!)}>{e.actor}</button>:e.user_id?<button type="button" className="link" onClick={()=>onProfile(e.user_id!)}>{e.user_id===userId?'Toi':e.actor}</button>:e.actor}</strong><span>{activity?e.label+' · '+fmt(Number(e.quantity))+' '+(e.unit??''):e.label}</span><small>{activity?'Activité':honor?(team?'Succès d’équipe':'Succès personnel'):(team?'Challenge collectif réussi':'Bonus obtenu')} · {relativeFeedTime(e.occurred_at,e.activity_date,now)}</small>
   {reactions&&e.kind!=='team_bonus'&&<div className="feed-reactions" role="group" aria-label="Réactions">{reactionOptions.map(r=><button type="button" key={r.key} className={reactions.mine===r.key?'selected':'outline'} disabled={archived||reacting.includes(e.id)} aria-label={r.label+' : '+reactions[r.key]} aria-pressed={reactions.mine===r.key} onClick={()=>void react(e,r.key)}>{r.emoji} {reactions[r.key]}</button>)}</div>}</div>
   {!activity&&<strong className="success-points">{honor?'Obtenu':e.points!=null?'+'+fmt(Number(e.points))+' pts'+(e.kind==='team_bonus'?' / membre':''):'Réussi'}</strong>}
  </li>
 })}</ul>}
 {expanded&&loadedFilter===filter&&cursor&&<button type="button" className="outline" disabled={pending} onClick={()=>void load(cursor)}>{pending?'Chargement…':'Voir plus d’actualités'}</button>}
 </section>
}

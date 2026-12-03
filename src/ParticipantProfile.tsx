import {useEffect,useRef,useState} from 'react'
import {db} from './supabase'
import {readWithTimeout} from './read-timeout.mjs'
import ProfileStatisticsPanel from './ProfileStatisticsPanel'
import type {ProfileStatistics} from './profile-statistics.mjs'
import {Glyph,SportIcon} from './ui'
import {EarnedBonusTags} from './EarnedBonusTags'
import {HonorList} from './RecentSuccesses'
import type {SuccessProgress} from './RecentSuccesses'
import {ActivityVisibility} from './ActivityVisibility'
import type {Honor,SuccessCatalog} from './RecentSuccesses'
import type {EarnedBonus} from './EarnedBonusTags'
type Profile={can_view_activities?:boolean;activity_visibility?:'all'|'team'|'private';success_progress?:Record<string,SuccessProgress>|null;honors?:Honor[];success_catalog?:SuccessCatalog[];custom_name?:boolean|null;can_view_statistics?:boolean;statistics?:ProfileStatistics|null;history_version?:string;name:string;team:string|null;points:number;weekly_points:number;total:number;rows:{id:string;activity_date:string;label:string;unit:string;quantity:number;is_group:boolean;points:number;earned_bonuses?:EarnedBonus[]}[];bonus_rows:{id:string;activity_date:string;label:string;points:number;kind:'group'|'qr'|'automatic'}[];bonus_total:number|null;sport_total:number;quota_count:number|null;favorite_activity:{label:string;points:number}|null;best_friend?:{name:string;activities:number}|null}
const DISPLAY_STEP = 10
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
export default function ParticipantProfile({cid,plannedEnd,userId,week,viewerId,onRenamed,onVisibilityChanged}:{cid:string;plannedEnd?:string;userId:string;week:string;viewerId:string;onRenamed:(name:string)=>void;onVisibilityChanged:()=>void}){
 const [data,D]=useState<Profile|null>(null),[error,E]=useState(''),[loading,L]=useState(true)
 const [visibleCount,SetVisibleCount]=useState(DISPLAY_STEP)
 const [bonusVisibleCount,SetBonusVisibleCount]=useState(DISPLAY_STEP)
 const [loadingMore,SetLoadingMore]=useState(false),[moreError,SetMoreError]=useState(''),[historyChanged,SetHistoryChanged]=useState(false),[reload,Reload]=useState(0)
 const nextOffset=useRef(0), request=useRef<AbortController|null>(null), morePending=useRef(false)
 const [editingName,EditingName]=useState(false),[name,Name]=useState(''),[saving,Saving]=useState(false),[nameError,NameError]=useState('')
 const own=userId===viewerId
 async function saveName(value:string|null){if(!db||!own||saving||loadingMore||(value!==null&&(!value.trim()||value.trim().length>60)))return;Saving(true);NameError('');try{const {data:updated,error}=await db.rpc('rename_my_event_profile',{p_challenge:cid,p_name:value});if(error)throw error;D(old=>old?{...old,name:updated,custom_name:value!==null}:old);EditingName(false);onRenamed(updated)}catch(e){NameError(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}finally{Saving(false)}}
 function rename(e:React.FormEvent){e.preventDefault();void saveName(name)}

 // The existing RPC returns up to 50 activities. Reveal them in groups
 // of ten and fetch another server page only when the local buffer is used.
 useEffect(()=>{
   const controller=new AbortController()
   request.current=controller
   morePending.current=false
   nextOffset.current=0
   L(true); E(''); D(null); SetVisibleCount(DISPLAY_STEP); SetBonusVisibleCount(DISPLAY_STEP)
   SetLoadingMore(false); SetMoreError(''); SetHistoryChanged(false)
   async function load(){
     try {
       if(!db) throw Error('Supabase non configuré')
       const {data,error}=await readWithTimeout(db.rpc('participant_profile',{
         p_challenge:cid,p_user:userId,p_week:week,p_offset:0
       }),20000,controller.signal)
       if(error) throw error
       if(!data) throw Error('Profil non accessible.')
       if(controller.signal.aborted) return
       const profile=data as Profile
       nextOffset.current=profile.rows.length
       D(profile)
     } catch(e) {
       if(!controller.signal.aborted) E(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))
     } finally {
       if(!controller.signal.aborted) L(false)
     }
   }
   void load()
   return()=>controller.abort()
 },[cid,userId,week,reload])

 async function loadMore(){
   const controller=request.current
   if(!db||!data||!controller||controller.signal.aborted||morePending.current||saving||historyChanged) return
   const target=Math.min(visibleCount+DISPLAY_STEP,data.total)
   if(target<=data.rows.length){SetVisibleCount(target);return}
   morePending.current=true
   SetLoadingMore(true);SetMoreError('')
   try {
     const {data:result,error}=await readWithTimeout(db.rpc('participant_profile',{
       p_challenge:cid,p_user:userId,p_week:week,p_offset:nextOffset.current
     }),20000,controller.signal)
     if(error) throw error
     if(controller.signal.aborted||request.current!==controller) return
     if(!result){D(null);E('Profil non accessible.');return}
     const page=result as Profile
     const seen=new Set(data.rows.map(row=>row.id))
     if(page.can_view_statistics!==data.can_view_statistics||page.can_view_activities!==data.can_view_activities){D(null);Reload(v=>v+1);return}
     if(page.total!==data.total
        || (data.history_version!==undefined && page.history_version!==data.history_version)
        || JSON.stringify(page.bonus_rows)!==JSON.stringify(data.bonus_rows)
        || JSON.stringify(page.honors)!==JSON.stringify(data.honors)
        || JSON.stringify(page.success_catalog)!==JSON.stringify(data.success_catalog)
        || page.rows.some(row=>seen.has(row.id))
        || !page.rows.length) {
       SetHistoryChanged(true)
       SetMoreError('L’historique a changé. Recharge-le pour afficher les données à jour.')
       return
     }
     const rows=[...data.rows,...page.rows]
     nextOffset.current+=page.rows.length
     D({...page,rows,success_progress:data.success_progress,statistics:page.can_view_statistics===true?data.statistics:null})
     SetVisibleCount(Math.min(target,rows.length,page.total))
   } catch(e) {
     if(!controller.signal.aborted) SetMoreError(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))
   } finally {
     if(!controller.signal.aborted&&request.current===controller){
       morePending.current=false
       SetLoadingMore(false)
     }
   }
 }
 return <section>{loading?<p>Chargement du profil…</p>:error?<p role="alert" className="admin-error">{error} <button type="button" className="link" onClick={()=>Reload(v=>v+1)}>Réessayer</button></p>:data&&<>
 <div className={'profile-identity'+(data.can_view_statistics===true&&data.best_friend?' has-best-friend':'')}><div className="profile-identity-main"><div className="section-heading profile-name-heading"><h2>{data.name}</h2>{own&&!editingName&&<button type="button" className="link" style={{color:'var(--muted)',margin:0,padding:8,minWidth:44,minHeight:44}} aria-label="Modifier mon nom pour cet événement" title="Modifier mon nom pour cet événement" disabled={loadingMore} onClick={()=>{Name(data.name);NameError('');EditingName(true)}}><svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false"><path d="m16 3 5 5M4 20l4-1 13-13a2.8 2.8 0 0 0-4-4L4 15l-1 6z"/></svg></button>}</div>{own&&editingName&&<form className="profile-name-form" onSubmit={rename}><p className="sub">Ce nom est utilisé uniquement pour cette édition.</p><label>Nom pour cet événement<input required maxLength={60} value={name} onChange={e=>Name(e.target.value)} disabled={saving}/></label><div className="admin-actions"><button disabled={saving||loadingMore||!name.trim()}>Enregistrer</button>{data.custom_name&&<button type="button" className="outline" disabled={saving||loadingMore} onClick={()=>void saveName(null)}>Utiliser mon nom de compte</button>}<button type="button" className="outline" disabled={saving} onClick={()=>EditingName(false)}>Annuler</button></div>{nameError&&<p className="admin-error" role="alert">{nameError}</p>}</form>}<p>{data.team??'Sans équipe'}</p></div>{data.can_view_statistics===true&&<aside className="profile-favorite" aria-label="Activité favorite"><span className="favorite-sport-icon">{data.favorite_activity?<SportIcon label={data.favorite_activity.label}/>:<Glyph name="trophy" size={24}/>}</span><div><small>Activité favorite</small><strong>{data.favorite_activity?.label??'À découvrir'}</strong><span>{data.favorite_activity?fmt(data.favorite_activity.points)+' pts cumulés':'Aucun point sportif pour le moment'}</span></div>{data.favorite_activity&&<Glyph name="trophy" size={21}/>}</aside>}{data.can_view_statistics===true&&data.best_friend&&<aside className="profile-favorite profile-best-friend" aria-label="Meilleur ami"><span className="favorite-sport-icon"><Glyph name="team" size={24}/></span><div><small>Meilleur ami</small><strong>{data.best_friend.name}</strong><span>{fmt(data.best_friend.activities)} activité{data.best_friend.activities>1?'s':''} en groupe</span></div></aside>}</div><div className="profile-scores"><div><small>Points cumulés</small><strong>{fmt(data.points)} pts</strong></div><div><small>Semaine sélectionnée</small><strong>{fmt(data.weekly_points)} pts</strong></div>{data.can_view_statistics===true&&<div><small>Quotas hebdomadaires atteints</small><strong>{fmt(data.quota_count??0)}</strong></div>}</div>
 {own&&data.activity_visibility&&<ActivityVisibility value={data.activity_visibility} onSaved={value=>{D(old=>old?{...old,activity_visibility:value}:old);onVisibilityChanged()}}/>}
 {data.can_view_statistics!==true&&data.can_view_activities!==false&&<p className="sub">Seuls ce participant et ses coéquipiers peuvent voir ses statistiques et le détail de ses bonus.</p>}
 {data.honors!==undefined&&data.success_catalog!==undefined&&<HonorList rows={data.honors} catalog={data.success_catalog} progress={own?data.success_progress:undefined} own={own}/>}
 {data.statistics&&data.can_view_statistics===true&&<ProfileStatisticsPanel key={cid+'|'+userId+'|'+reload} stats={data.statistics} plannedEnd={plannedEnd} total={data.total} bonusTotal={data.bonus_total??0} bonusCount={data.bonus_rows?.length??0}/>}
 {data.can_view_activities===false?<p className="notice">Ce participant a choisi de limiter la visibilité de ses activités.</p>:<>
 <div className="section-heading profile-table-heading"><h3 className="profile-subtitle"><Glyph name="activity" size={19}/> Activités ({data.total})</h3><strong>{fmt(data.sport_total??0)} pts</strong></div>
 {data.rows.length?<div className="scroll"><table className="profile-history-table"><colgroup><col className="profile-date"/><col className="profile-label"/><col className="profile-detail"/><col className="profile-points"/></colgroup><thead><tr><th>Date</th><th>Sport</th><th>Quantité</th><th>Points</th></tr></thead><tbody>{data.rows.slice(0,visibleCount).map(r=><tr key={r.id} className={r.earned_bonuses?.length?'bonus-earned-row':undefined}><td>{r.activity_date}</td><td><span className="sport-name"><SportIcon label={r.label}/>{r.label}</span>{r.is_group&&<small className="group-tag">En groupe</small>}{data.can_view_statistics===true&&<EarnedBonusTags bonuses={r.earned_bonuses}/>}</td><td>{fmt(r.quantity)} {r.unit}</td><td>{fmt(r.points)} pts</td></tr>)}</tbody><tfoot><tr><th colSpan={3}>Total des activités sportives (édition)</th><th>{fmt(data.sport_total)} pts</th></tr></tfoot></table></div>:<p>Aucune activité sportive.</p>}
 {moreError&&<p role="alert" className="admin-error">{moreError}</p>}
 {visibleCount<data.total&&<div className="profile-load-more">
   <button type="button" className="outline" disabled={loadingMore||saving} onClick={()=>historyChanged?Reload(v=>v+1):void loadMore()}>{loadingMore?'Chargement…':historyChanged?'Recharger l’historique':'Charger plus'}</button>
   <small>{Math.min(visibleCount,data.rows.length)} / {data.total} activités</small>
 </div>}
 </>}
 {data.can_view_statistics===true&&<div className="profile-bonus"><div className="section-heading"><h3 className="profile-subtitle reward-subtitle"><Glyph name="bolt" size={19}/> Points bonus ({data.bonus_rows?.length??0})</h3><strong className="profile-bonus-total">+{fmt(data.bonus_total??0)} pts</strong></div>
 {data.bonus_rows?.length?<div className="scroll"><table className="profile-history-table profile-bonus-table"><colgroup><col className="profile-date"/><col className="profile-label"/><col className="profile-detail"/><col className="profile-points"/></colgroup><thead><tr><th>Date</th><th>Bonus</th><th>Type</th><th>Points</th></tr></thead><tbody>{data.bonus_rows.slice(0,bonusVisibleCount).map(b=><tr key={b.kind+'|'+b.id}><td>{b.activity_date}</td><td>{b.label}</td><td>{b.kind==='group'?'Groupe':b.kind==='automatic'?'Automatique':'Activité bonus'}</td><td>+{fmt(b.points)} pts</td></tr>)}</tbody><tfoot><tr><th colSpan={3}>Total des bonus</th><th>+{fmt(data.bonus_total??0)} pts</th></tr></tfoot></table></div>:<p>Aucun bonus obtenu.</p>}
 {(data.bonus_rows?.length??0)>bonusVisibleCount&&<div className="profile-load-more"><button type="button" className="outline" onClick={()=>SetBonusVisibleCount(v=>v+DISPLAY_STEP)}>Charger plus</button><small>{Math.min(bonusVisibleCount,data.bonus_rows.length)} / {data.bonus_rows.length} bonus</small></div>}
 </div>}</>}</section>
}

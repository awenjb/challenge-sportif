import {formatDateRange} from './portal-utils.mjs'
import {torontoDate,festiveTheme,effectiveEventTheme,watchTorontoDate} from './seasonal-theme.mjs'
import React,{lazy,Suspense,useEffect,useMemo,useRef,useState} from 'react'
import {createRoot} from 'react-dom/client'
import type {Session} from '@supabase/supabase-js'
import {db,redirectTo,initialAuthCallback} from './supabase'
import {authRedirect,callbackOutcome,clearAuthCallback} from './auth-flow.mjs'
import {onboardingScreen} from './onboarding-screen.mjs'
import {scoreBreakdown,weekStart} from './scoring.mjs'
import {fetchAllRows} from './pagination.mjs'
import {readWithTimeout} from './read-timeout.mjs'
import {startVisibleRefresh,screenRefreshInterval} from './visible-refresh.mjs'
import './style.css'
import {orderSports} from './sports-order.mjs'
import {visibleEditions,showEditionStatus,editionOptionLabel} from './edition-visibility.mjs'
import {Landing,LandingVideo,defaultHome,fetchHome} from './Landing'
import {EventPortal,EventInviteClaim} from './EventPortal'
import {EventStyleHeader} from './EventDesign'
import {eventInvitation,eventLink,clearEventLink,enrolledEventId} from './event-invite.mjs'
import type {EventInvitation} from './event-invite.mjs'
import type {EventCard} from './EventPortal'
import TeamTimeline from './TeamTimeline'
import {AccountPrivacy,PrivacyPolicy} from './Privacy'
import HelpCenter from './HelpCenter'
import {EventRegulation} from './EventRegulation'
import {BonusClaim} from './BonusActivities'
import FeaturedEvents from './FeaturedEvents'
import ActivityFeed from './ActivityFeed'
import SportRecap from './SportRecap'
import {Medal} from './SuccessMedal'
import {TeamIdentity,TeamCollective} from './TeamUpgrade'
import type {FeedEntry} from './ActivityFeed'
import type {FeaturedBonus} from './FeaturedEvents'
import type {BonusActivity,ClaimedBonus} from './BonusActivities'
import {bonusToken,clearBonusLink} from './bonus-utils.mjs'
import {groupBonus,groupBonusRows,intensityDescription} from './group-utils.mjs'
import {automaticBonusRows} from './automatic-bonus.mjs'
import type {AutomaticBonusRule} from './automatic-bonus.mjs'
import BonusCatalog from './BonusCatalog'
import {TeamInviteShare,TeamInviteClaim} from './TeamInvitation'
import {teamInvitation,teamInvitationLink,clearTeamInvitation} from './team-invite.mjs'
import type {CollectiveOffer} from './BonusCatalog'
import {EarnedBonusTags} from './EarnedBonusTags'
import type {ActivityBonusAward,QRBonusOffer} from './EarnedBonusTags'
import {Brand,BrandBolt,Empty,Glyph,MainNav,Progress,Ranking,Status,SportIcon,TeamDetails,TeamOverview,useTheme} from './ui'
declare const __APP_VERSION__: string
const AdminPanel=lazy(()=>import('./AdminPanel'))
const ParticipantProfile=lazy(()=>import('./ParticipantProfile'))
const TeamProfile=lazy(()=>import('./TeamProfile'))
type Challenge=EventCard&{team_scoring?:string;group_bonus_points?:number;group_bonus_min_members?:number;group_bonus_weekly_limit?:number}
type Rule={id:string;label:string;unit:string;units_per_point:number;full_rate_limit:number|null;excess_rate:number;second_rate_limit?:number|null;final_rate?:number;weekly_points_cap?:number|null;rounding?:'none'|'floor'|'nearest'}
type Activity={id:string;rule_id:string;activity_date:string;quantity:number;group_member_ids?:string[]}
type Member={team_id:string|null;display_name?:string}
type Rank=import('./ui').Rank
type Team={id:string;name:string;invite_code:string;members:number;emblem?:string;motto?:string}
type DashboardSummary={quota_count:number;activity_feed?:FeedEntry[];bonus_total?:number;points:number;rank:number;participant_count:number;daily_points:number|null;rank_change:number|null;featured_bonuses?:FeaturedBonus[];team:{team_id:string;mode:string;points:number;weekly_points:number;rank:number;team_count:number;daily_points:number|null;rank_change:number|null}|null}
type RankingBundle={individual:Rank[];teams:Rank[]}
type Peer={id:string;name:string}
const fmt=(n:number)=>new Intl.NumberFormat('fr-CA',{maximumFractionDigits:2}).format(n)
const today=torontoDate
const dailyPoints=(n:number|null|undefined)=>n==null?null:(Number(n)>0?'+':'')+fmt(Number(n))+' pts aujourd’hui'
const dailyRank=(n:number|null|undefined)=>n==null?null:Number(n)===0?'Position stable aujourd’hui':(Number(n)>0?'↑ ':'↓ ')+fmt(Math.abs(Number(n)))+' place(s) aujourd’hui'
const demoRules:Rule[]=[["Course","km",1,75],["Natation","m",250,15000],["Marche","km",2,25],["Vélo","km",3,300],["Randonnée","km",0.5,50],["Push-ups","rép.",40,600],["Squats","rép.",80,1200],["Fentes","rép.",60,900],["Burpees","rép.",20,300],["Planche","min",2,30],["Aviron","km",2,100],["Escalade","min",8,300],["Étirements","min",12,300],["Yoga","min",12,300],["Entraînement en circuit","min",6,300],["Musculation","min",8,300],["Patinage","min",8,300],["Ski","min",8,300],["Intensité faible","min",12,300],["Intensité modérée","min",8,300],["Intensité élevée","min",6,300]].map((a,i)=>({id:String(i),label:String(a[0]),unit:String(a[1]),units_per_point:Number(a[2]),full_rate_limit:a[3]===null?null:Number(a[3]),excess_rate:0}))
function App(){
 const {theme,toggle}=useTheme()
 const [calendarDate,CalendarDate]=useState(torontoDate)
 useEffect(()=>watchTorontoDate({window,document,onDate:CalendarDate}),[])
 const seasonalPalette=festiveTheme(calendarDate)
 const [activityAwards,ActivityAwards]=useState<ActivityBonusAward[]>([]),[qrOffers,QROffers]=useState<QRBonusOffer[]>([])
 const [collectiveOffers,CollectiveOffers]=useState<CollectiveOffer[]>([])
 const bonusJump=useRef(false)
 const [automaticRules,AutomaticRules]=useState<AutomaticBonusRule[]>([])
 const [pendingEvent,PendingEvent]=useState(()=>eventInvitation(window.location.href))
 const [pendingTeam,PendingTeam]=useState(()=>teamInvitation(window.location.href))
 const [pendingBonus,PendingBonus]=useState(()=>bonusToken(window.location.href)),[bonusActivities,BonusActivities]=useState<BonusActivity[]>([])
 const [groupIds,GroupIds]=useState<string[]>([]),[profileId,ProfileId]=useState(''),[teamProfileId,TeamProfileId]=useState('')
 const [page,Page]=useState<'home'|'challenge'|'privacy'|'account'|'help'>(()=>bonusToken(window.location.href)||teamInvitation(window.location.href)||eventInvitation(window.location.href)?'challenge':'home'),[home,Home]=useState(defaultHome)
 const helpBack=useRef<'home'|'challenge'|'privacy'|'account'>('home')
 const openHelp=()=>{if(page!=='help'){helpBack.current=page;Page('help');window.scrollTo(0,0)}}
 const closeHelp=()=>{Page(helpBack.current);window.scrollTo(0,0)}
 const [teamDetails,TD]=useState<TeamDetails|null>(null)
 const [dashboard,Dashboard]=useState<DashboardSummary|null>(null)
 const [teamPeers,TeamPeers]=useState<Peer[]>([])
 const [historyRule,HistoryRule]=useState(''),[historyWeek,HistoryWeek]=useState(false)
 const [historyLimit,HistoryLimit]=useState(10),[bonusHistoryLimit,BonusHistoryLimit]=useState(10)
 const [session,S]=useState<Session|null>(null),[ready,R]=useState(!db),[recovery,SR]=useState(false),[mode,M]=useState('login'),[email,E]=useState(''),[password,P]=useState(''),[name,N]=useState(''),[notice,SetNotice]=useState<{text:string;scope?:string}|null>(null),[busy,B]=useState(false)
 const [authFeedback,AuthFeedback]=useState<'waiting'|'confirmed'|'invalid'|'check'|null>(null),[otp,OTP]=useState(''),[authDetail,AuthDetail]=useState('')
 const authHandled=useRef(false)
 const [contextOwner,ContextOwner]=useState(''),[contextError,ContextError]=useState('')
 const [challenges,C]=useState<Challenge[]>([]),[cid,SC]=useState(''),[rules,Rules]=useState<Rule[]>([]),[activities,A]=useState<Activity[]>([]),[member,Member]=useState<Member|null>(null),[team,T]=useState<Team|null>(null),[individual,I]=useState<Rank[]>([]),[teams,TR]=useState<Rank[]>([]),[adminUser,Admin]=useState(''),[profile,Profile]=useState(''),[tab,Tab]=useState('Accueil'),[ruleId,RI]=useState(''),[date,D]=useState(today()),[quantity,Q]=useState(''),[edit,Edit]=useState(''),[teamName,TN]=useState(''),[code,Code]=useState(''),[week,W]=useState(weekStart(today())),[suspended,Suspended]=useState(false)
 const [moderation,Moderation]=useState<{uid:string;ids:string[]}>({uid:'',ids:[]})
 const isAdmin=!!session&&adminUser===session.user.id
 const managedIds=moderation.uid===session?.user.id?moderation.ids:[]
 const hasManagement=isAdmin||managedIds.length>0
 const canManage=isAdmin||managedIds.includes(cid)
 const visibleChallenges=visibleEditions(session&&contextOwner===session.user.id?challenges:[],isAdmin||managedIds.length>0).filter(c=>c.status!=='draft'||isAdmin||managedIds.includes(c.id))
 const challenge=visibleChallenges.find(c=>c.id===cid)
 const userScope=useRef(''),challengeRequest=useRef(0)
 userScope.current=session?.user.id??''
 const loadHome=async()=>{Home(await fetchHome())}
 useEffect(()=>{if(page==='home')loadHome().catch(safe)},[page])
 const activeRule=rules.find(r=>r.id===ruleId)
 const [loadedId,LoadedId]=useState(''),[loading,Loading]=useState(false),[refreshError,RefreshError]=useState('')
 const [dataRevision,DataRevision]=useState(0),[dataError,DataError]=useState(''),[loadedView,LoadedView]=useState('')
 const scope=useRef(''),request=useRef(0),rankRequest=useRef(0)
 const baseRead=useRef<AbortController|null>(null),viewRead=useRef<AbortController|null>(null)
 const enrolled=challenge?.enrolled===true
 const flow=onboardingScreen({page,ready,recovery,feedback:authFeedback,callbackPending:initialAuthCallback.active&&!authHandled.current,connected:!!session,event:!!pendingEvent,team:!!pendingTeam,bonus:!!pendingBonus})
 const participantPage=!flow&&page==='challenge'&&!recovery&&tab!=='Administration'&&!suspended&&enrolled
 const loadMode=tab==='Activités'?'personal':tab==='Barèmes'?'rules':'basic'
 const key=(session?.user.id??'')+'|'+cid+'|'+loadMode+'|'+participantPage+'|'+dataRevision
 scope.current=key
 const viewScope=useRef('')
 const viewKey=(session?.user.id??'')+'|'+cid+'|'+(['Classements','Équipe'].includes(tab)?week:'')+'|'+tab+'|'+page+'|'+participantPage+'|'+dataRevision
 viewScope.current=viewKey
 const activeViewRequest=useRef<{key:string;promise:Promise<void>}|null>(null)
 const finished=!!challenge&&(!!challenge.archived||challenge.status==='closed'||challenge.ends_on<today())
 const canEnroll=!!challenge&&challenge.registration_open!==false&&challenge.access_mode!=='private'&&challenge.status==='published'&&!challenge.archived&&challenge.ends_on>=today()
 const canJoinTeam=!!challenge&&challenge.status==='published'&&!challenge.archived&&challenge.ends_on>=today()
 const canEdit=!!challenge&&challenge.status==='published'&&!challenge.archived
 const canAdd=canEdit&&!!challenge&&challenge.starts_on<=today()
 const dataReady=participantPage&&loadedId===key
 const viewReady=loadedView===viewKey
 const restrictedPreview=!enrolled
 useEffect(()=>{if(!enrolled&&tab!=='Administration'&&tab!=='Accueil')Tab('Accueil')},[enrolled,tab])
 const goToBonuses=()=>{bonusJump.current=true;Tab('Barèmes')}
 useEffect(()=>{if(tab!=='Barèmes'){bonusJump.current=false;return}if(bonusJump.current&&dataReady){const heading=document.getElementById('bonus-catalog-heading');if(heading){bonusJump.current=false;heading.focus({preventScroll:true});heading.scrollIntoView({block:'start'})}}},[tab,dataReady])
 const noticeKey=(targetPage=page,targetTab=tab,targetCid=cid,targetProfile=profileId,targetTeam=teamProfileId)=>JSON.stringify([session?.user.id??'',targetPage,targetTab,targetCid,targetTab==='Profil'?(targetProfile||session?.user.id||''):'',targetTab==='Profil équipe'?targetTeam:''])
 const noticeScope=noticeKey()
 const currentNoticeScope=useRef(noticeScope)
 currentNoticeScope.current=noticeScope
 const Msg=(text:string)=>SetNotice(text?{text}:null)
 const Success=(text:string,target=noticeScope)=>SetNotice({text,scope:target})
 useEffect(()=>{
   if(!notice?.scope)return
   if(notice.scope!==noticeScope){SetNotice(current=>current===notice?null:current);return}
   const timer=window.setTimeout(()=>SetNotice(current=>current===notice?null:current),5000)
   return()=>window.clearTimeout(timer)
 },[notice,noticeScope])
 const participantBusy=busy||loading||!dataReady
 const safe=(e:unknown)=>{if(userScope.current===(session?.user.id??''))Msg(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))}
 const runLock=useRef(false)
 const run=async(fn:()=>Promise<void>)=>{if(runLock.current)return;runLock.current=true;B(true);Msg('');try{await fn()}catch(e){safe(e)}finally{runLock.current=false;B(false)}}
 function must<R extends {data:unknown;error:unknown}>(r:R):R['data']{if(r.error)throw r.error;return r.data}
 useEffect(()=>{if(!db)return;const {data:{subscription}}=db.auth.onAuthStateChange((event,s)=>{S(s);R(true);if(event==='PASSWORD_RECOVERY'){SR(true);Page('challenge')}if(event==='SIGNED_OUT'){AuthFeedback(null);AuthDetail('');OTP('');P('');M('login')}});return()=>subscription.unsubscribe()},[])
 useEffect(()=>{
  if(!ready||authHandled.current||!initialAuthCallback.active)return
  authHandled.current=true
  const outcome=callbackOutcome(initialAuthCallback,session)
  if(outcome==='recovery'||recovery){SR(true);Page('challenge')}
  else if(outcome){AuthFeedback(outcome);M('login');Page(pendingEvent||pendingTeam||pendingBonus?'challenge':'home')}
  window.history.replaceState(window.history.state,'',clearAuthCallback(window.location.href))
  initialAuthCallback.token=null
 },[ready,session,recovery])
 const authReturn=(kind:'confirm'|'recovery')=>authRedirect(pendingEvent?eventLink(redirectTo,pendingEvent.event,pendingEvent.code):pendingTeam?teamInvitationLink(redirectTo,pendingTeam.edition,pendingTeam.code):pendingBonus?redirectTo+'?bonus='+encodeURIComponent(pendingBonus):redirectTo,kind)
 const continueAuth=()=>{AuthFeedback(null);AuthDetail('');M('login');if(!session||pendingEvent||pendingTeam||pendingBonus)Page('challenge');else Page('home')}
 async function verifyEmailCode(e:React.FormEvent){
  e.preventDefault();if(!db||busy||!email.trim()||!/^\d{6,10}$/.test(otp))return
  B(true);AuthDetail('')
  try{const result=must(await db.auth.verifyOtp({email:email.trim(),token:otp,type:'signup'}));if(!result.session?.user.email_confirmed_at)throw Error('Confirmation non disponible');OTP('');P('');AuthFeedback('confirmed');Page(pendingEvent||pendingTeam||pendingBonus?'challenge':'home')}
  catch{AuthDetail('Code invalide ou expiré. Vérifie le dernier courriel reçu. Si le problème persiste, contacte le responsable du site.')}
  finally{B(false)}
 }
 async function loadChallenges(preferredEdition?:string){
  if(!db||!session)return
  const uid=session.user.id,seq=++challengeRequest.current
  ContextError('')
  const current=()=>userScope.current===uid&&challengeRequest.current===seq
  let access: {profile:{display_name:string;suspended:boolean};is_admin:boolean;event_ids:string[];challenges:Challenge[]}|null
  try{access=must(await readWithTimeout(db.rpc('my_app_context'))) as {profile:{display_name:string;suspended:boolean};is_admin:boolean;event_ids:string[];challenges:Challenge[]}|null}catch(e){if(current())ContextError(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e));throw e}
  if(!current())return
  if(!access){Admin('');Moderation({uid:'',ids:[]});C([]);SC('');ContextError('Profil utilisateur introuvable. Contacte le responsable du site.');throw Error('Profil utilisateur introuvable. Contacte le responsable du site.')}
  const admin=access.is_admin===true,ids=access.event_ids??[],data=access.challenges??[]
  Profile(access.profile.display_name);Suspended(Boolean(access.profile.suspended))
  Admin(admin?uid:'');Moderation(old=>old.uid===uid&&old.ids.join('|')===ids.join('|')?old:{uid,ids})
  C(old=>JSON.stringify(old)===JSON.stringify(data)?old:data)
  ContextOwner(uid)
  if(preferredEdition&&!data.some(c=>c.id===preferredEdition))throw Error('Tu n’as plus accès à cet événement. Actualise la liste de tes inscriptions.')
  SC(old=>preferredEdition??(data.some(c=>c.id===old)?old:data.find(c=>c.enrolled)?.id??data[0]?.id??''))
  return data
 }
 const homeRefresh=useRef(false)
 useEffect(()=>{if(page!=='home'){homeRefresh.current=true;return}if(session&&homeRefresh.current&&contextOwner===session.user.id){homeRefresh.current=false;void loadChallenges().catch(safe)}},[page,session?.user.id,contextOwner])
 const managementRefresh=useRef(loadChallenges)
 managementRefresh.current=loadChallenges
 useEffect(()=>{if(flow||!session||contextOwner!==session.user.id||page!=='challenge'||tab!=='Administration')return;return startVisibleRefresh({document,window,interval:screenRefreshInterval('Administration'),refresh:()=>managementRefresh.current().catch(safe)})},[session?.user.id,page,tab,contextOwner,flow])
 // Only the active screen requests its supplementary data.
 async function refreshRankings(id: string, force = false): Promise<void> {
   if (!db || !session || !id || !participantPage || viewScope.current !== viewKey) return
   if (restrictedPreview||!['Accueil', 'Classements', 'Équipe', 'Activités', 'Barèmes'].includes(tab)) return
   if (!force && activeViewRequest.current?.key === viewKey) return activeViewRequest.current.promise

   viewRead.current?.abort()
   const controller=new AbortController()
   viewRead.current=controller
   const read=<T,>(query:{abortSignal(signal:AbortSignal):PromiseLike<T>})=>readWithTimeout(query,20000,controller.signal)
   const seq = ++rankRequest.current
   const current = () => !controller.signal.aborted && viewScope.current === viewKey && rankRequest.current === seq
   const task = (async () => {
     try {
       if (tab === 'Accueil') {
         const data = must(await read(db!.rpc('my_dashboard_summary', {p_challenge:id,p_week:weekStart(today())}))) as DashboardSummary|null
         if (current()) Dashboard(data)
       } else if (tab === 'Classements') {
         const data = must(await read(db!.rpc('ranking_bundle', {p_challenge:id,p_week:week}))) as RankingBundle|null
         if (!data) throw Error('Classements non accessibles.')
         if (current()) { I(data.individual); TR(data.teams) }
       } else if (tab === 'Équipe') {
         const details=must(await read(db!.rpc('my_team_details',{p_challenge:id,p_week:week}))) as TeamDetails|null
         if(current()){TD(details);if(details)T(old=>old?.id===details.team_id?{...old,members:details.members.length,emblem:details.emblem??old.emblem,motto:details.motto??old.motto}:old)}
       } else if (tab === 'Activités') {
         const [awards, peers] = await Promise.all([
           read(db!.rpc('my_activity_bonus_awards', {p_challenge:id})),
           read(db!.rpc('my_team_peers', {p_challenge:id}))
         ])
         if (current()) {
           ActivityAwards(must(awards) as ActivityBonusAward[])
           TeamPeers(must(peers) as Peer[])
         }
       } else if (tab === 'Barèmes') {
         const [offers,collective]=await Promise.all([read(db!.rpc('qr_bonus_catalog',{p_challenge:id})),read(db!.rpc('collective_bonus_catalog',{p_challenge:id}))])
         if(current()){QROffers(must(offers) as QRBonusOffer[]);CollectiveOffers(must(collective) as CollectiveOffer[])}
       }
       if (current()) { RefreshError(''); LoadedView(viewKey) }
     } catch (e) {
       if (!current()) return
       RefreshError(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))
       throw e
     } finally {
       controller.abort()
       if (viewRead.current===controller) {viewRead.current=null;activeViewRequest.current=null}
     }
   })()
   activeViewRequest.current = {key:viewKey,promise:task}
   return task
 }

 // Membership/team are common; personal history is not needed for rankings,
 // team or profile. Changing the selected week never reloads all activities.
 async function refresh(id: string, refreshView = true) {
   if (!db || !session || !id || !participantPage || scope.current !== key) return
   baseRead.current?.abort()
   const controller=new AbortController()
   baseRead.current=controller
   const read=<T,>(query:{abortSignal(signal:AbortSignal):PromiseLike<T>})=>readWithTimeout(query,20000,controller.signal)
   const seq = ++request.current
   const current = () => !controller.signal.aborted && scope.current === key && request.current === seq
   Loading(true); DataError('')
   try {
     const context=must(await read(db.rpc('my_edition_context',{p_challenge:id}))) as {member:Member;team:Team|null}|null
     if (!current()) return
     const member=context?.member??null
     const team=context?.team??null
     let sports: Rule[] = []
     let history: Activity[] = []
     let bonusHistory: BonusActivity[] = []
     let autoRules: AutomaticBonusRule[] = []

     if ((loadMode === 'rules' && !restrictedPreview) || (loadMode === 'personal' && member)) {
       const [rr, ab] = await Promise.all([
         read(db.from('rules').select('*').eq('challenge_id',id).order('sort_order')),
         read(db.rpc('automatic_bonus_rules',{p_challenge:id,p_include_earned:loadMode==='personal'}))
       ])
       sports = orderSports(must(rr) as Rule[])
       autoRules = must(ab) as AutomaticBonusRule[]
     }
     if (!current()) return
     if (loadMode === 'personal' && member) {
       const [aa, bb] = await Promise.all([
         fetchAllRows((from,to)=>read(db!.from('activities').select('id,rule_id,activity_date,quantity,group_member_ids').eq('challenge_id',id).eq('user_id',session.user.id).order('activity_date',{ascending:false}).order('id').range(from,to)),250,current),
         fetchAllRows((from,to)=>read(db!.rpc('my_bonus_activities',{p_challenge:id}).order('activity_date',{ascending:false}).order('id').range(from,to)),250,current)
       ])
       history = must(aa) as Activity[]
       bonusHistory = must(bb) as BonusActivity[]
     }
     if (!current()) return
     Member(member); T(team); Rules(sports)
     RI(old=>sports.some(rule=>rule.id===old)?old:sports[0]?.id??'')
     A(history); BonusActivities(bonusHistory); AutomaticRules(autoRules)
     LoadedId(key)
     if (refreshView) await refreshRankings(id,true)
   } catch (e) {
     if (!current()) return
     DataError(e instanceof Error?e.message:typeof e==='object'&&e&&'message' in e?String(e.message):String(e))
     throw e
   } finally {
     if (current()) Loading(false)
     controller.abort()
     if (baseRead.current===controller) baseRead.current=null
   }
 }
 useEffect(()=>{++request.current;++rankRequest.current;ContextOwner('');ContextError('');C([]);SC('');A([]);BonusActivities([]);AutomaticRules([]);ActivityAwards([]);QROffers([]);CollectiveOffers([]);Member(null);T(null);TD(null);Dashboard(null);TeamPeers([]);activeViewRequest.current=null;I([]);TR([]);Rules([]);Admin('');Moderation({uid:'',ids:[]});++challengeRequest.current;Suspended(false);Tab('Accueil');ProfileId('');TeamProfileId('');GroupIds([]);Profile('');LoadedId('');RefreshError('');Loading(false);if(session)loadChallenges().catch(safe)},[session?.user.id])
 // Reset sensitive state only when the account or edition changes.
 useEffect(()=>{
   ++request.current; ++rankRequest.current
   activeViewRequest.current=null
   bonusJump.current=false
   Edit(''); Q(''); GroupIds([]);  ProfileId('');TeamProfileId('')
   HistoryRule(''); HistoryWeek(false); LoadedId('')
   A([]); BonusActivities([]); AutomaticRules([]); ActivityAwards([]); QROffers([]);CollectiveOffers([])
   Rules([]); Member(null); T(null); TD(null); Dashboard(null); TeamPeers([])
   I([]); TR([]); RefreshError(''); DataError(''); LoadedView(''); Loading(false)
 },[cid,session?.user.id])

 useEffect(()=>{
   if (!participantPage || !session || !cid) { Loading(false); return }
   void refresh(cid,false).catch(()=>{})
   return ()=>{baseRead.current?.abort();baseRead.current=null}
 },[key,participantPage])

 useEffect(()=>{
   ++rankRequest.current
   activeViewRequest.current=null
   RefreshError(''); LoadedView('')
   if (!participantPage || !session || !cid) return
   if (tab==='Accueil') Dashboard(null)
   if (tab==='Classements') { I([]); TR([]) }
   if (tab==='Équipe') { TD(null) }
   if (tab==='Activités') { ActivityAwards([]); TeamPeers([]) }
   if (tab==='Barèmes') {QROffers([]);CollectiveOffers([])}
   if (['Accueil','Classements','Équipe'].includes(tab)) {
     const stop=startVisibleRefresh({document,window,interval:screenRefreshInterval(tab,finished),refresh:()=>refreshRankings(cid)})
     return ()=>{stop();viewRead.current?.abort();viewRead.current=null;activeViewRequest.current=null}
   }
   if (tab==='Activités'||tab==='Barèmes') void refreshRankings(cid).catch(()=>{})
   return ()=>{viewRead.current?.abort();viewRead.current=null;activeViewRequest.current=null}
 },[viewKey,participantPage,finished])
 async function auth(e:React.FormEvent){
  e.preventDefault();if(!db)return
  await run(async()=>{
   if(recovery){must(await db!.auth.updateUser({password}));SR(false);P('');AuthFeedback(null);Msg('Mot de passe modifié.');return}
   if(mode==='reset'){must(await db!.auth.resetPasswordForEmail(email.trim(),{redirectTo:authReturn('recovery')}));Msg('Si le compte existe, un courriel de réinitialisation a été envoyé.');return}
   if(mode==='signup'){
    const r=must(await db!.auth.signUp({email:email.trim(),password,options:{data:{display_name:name},emailRedirectTo:authReturn('confirm')}}))
    P('');AuthDetail('');AuthFeedback(r.session?'confirmed':'waiting')
    if(r.session)Page(pendingEvent||pendingTeam||pendingBonus?'challenge':'home')
    return
   }
   try{must(await db!.auth.signInWithPassword({email:email.trim(),password}));AuthFeedback(null);AuthDetail('');P('');Page(pendingEvent||pendingTeam||pendingBonus?'challenge':'home')}
   catch(e){if(typeof e==='object'&&e&&'code' in e&&e.code==='email_not_confirmed'){P('');AuthFeedback('waiting');AuthDetail('Ton adresse courriel doit être confirmée avant de te connecter.');return}throw e}
  })
 }

 const bonusPoints=Number(challenge?.group_bonus_points??0),bonusMin=Number(challenge?.group_bonus_min_members??3),bonusLimit=Number(challenge?.group_bonus_weekly_limit??1)
 const peers=viewReady?teamPeers:[]
 const bonusTotal=useMemo(()=>bonusActivities.reduce((s,b)=>s+Number(b.points),0),[bonusActivities])
 const weeklyQr=useMemo(()=>bonusActivities.filter(b=>weekStart(b.activity_date)===week),[bonusActivities,week])
 const bonusWeekly=useMemo(()=>weeklyQr.reduce((s,b)=>s+Number(b.points),0),[weeklyQr])
 const dismissEvent=()=>{PendingEvent(null);window.history.replaceState(window.history.state,'',clearEventLink(window.location.href))}
 const knownEventId=enrolledEventId(pendingEvent,visibleChallenges,contextOwner,session?.user.id,suspended)
 useEffect(()=>{
  if(flow!=='event'||!knownEventId||contextError)return
  dismissEvent();SC(knownEventId);Tab('Accueil');Page('challenge');AuthFeedback(null)
 },[flow,knownEventId,contextError])
 const existingEvent=async(id:string,signal:AbortSignal)=>{
  const uid=session?.user.id
  if(!uid||signal.aborted||userScope.current!==uid)return
  const target={event:id,code:null}
  let confirmed=enrolledEventId(target,visibleChallenges,contextOwner,uid,suspended)
  if(!confirmed){const data=await loadChallenges();if(signal.aborted||userScope.current!==uid)return;confirmed=enrolledEventId(target,data??[],uid,uid,suspended)}
  if(!confirmed)throw Error('Impossible de confirmer ton inscription. Réessaie.')
  if(signal.aborted||userScope.current!==uid)return
  dismissEvent();SC(confirmed);Tab('Accueil');Page('challenge');AuthFeedback(null)
 }
 const openEvent=(id:string)=>{if(!session){Page('challenge');return}if(!visibleChallenges.some(c=>c.id===id)){void run(async()=>{await loadChallenges(id);if(userScope.current===session.user.id){Tab('Accueil');Page('challenge');AuthFeedback(null)}});return}SC(id);Tab('Accueil');Page('challenge');AuthFeedback(null)}
 const inviteEvent=(invitation:EventInvitation)=>{PendingTeam(null);PendingBonus('');PendingEvent(invitation);window.history.replaceState(window.history.state,'',eventLink(window.location.href,invitation.event,invitation.code));Page('challenge')}
 const joinedEvent=async(id:string)=>{const uid=session?.user.id;if(userScope.current!==uid)return;await loadChallenges(id);if(userScope.current!==uid)return;dismissEvent();Tab('Accueil');Page('challenge');DataRevision(v=>v+1);Success('Inscription effectuée.',noticeKey('challenge','Accueil',id))}
 const dismissTeam=()=>{PendingTeam(null);window.history.replaceState(window.history.state,'',clearTeamInvitation(window.location.href))}
 const joinedTeam=async(id:string)=>{const uid=session?.user.id;if(userScope.current!==uid)return;await loadChallenges(id);if(userScope.current!==uid)return;dismissTeam();Page('challenge');Tab('Équipe');Success('Équipe rejointe.',noticeKey('challenge','Équipe',id));DataRevision(v=>v+1)}
 const dismissBonus=()=>{PendingBonus('');window.history.replaceState(window.history.state,'',clearBonusLink(window.location.href))}
 const claimedBonus=(result:ClaimedBonus)=>{if(userScope.current!==session?.user.id)return;dismissBonus();Page('challenge');Tab('Profil');ProfileId(session?.user.id??'');Success('Bonus ajouté : '+result.title+' (+'+fmt(Number(result.points))+' pts)',noticeKey('challenge','Profil',result.challenge_id,session?.user.id??''));if(cid!==result.challenge_id)SC(result.challenge_id);DataRevision(v=>v+1)}
 const originalGroupIds=activities.find(a=>a.id===edit)?.group_member_ids??[]
 const historicalPeers=groupIds.filter(id=>originalGroupIds.includes(id)&&!peers.some(p=>p.id===id))
 const groupValid=groupIds.length<=50&&groupIds.every(id=>originalGroupIds.includes(id)||(viewReady&&peers.some(p=>p.id===id)))
 const openProfile=(id:string)=>{ProfileId(id);Tab('Profil')}
 const openTeamProfile=(id:string)=>{TeamProfileId(id);Tab('Profil équipe')}
 const clearGroup=()=>{GroupIds([])}
 const weekActivities=useMemo(()=>activities.filter(a=>weekStart(a.activity_date)===week),[activities,week])
 const visibleActivities=useMemo(()=>(historyWeek?weekActivities:activities).filter(a=>!historyRule||a.rule_id===historyRule),[activities,weekActivities,historyWeek,historyRule])
 const validQuantity=Number.isFinite(Number(quantity))&&Number(quantity)>0&&Number(quantity)<=1000000
 const validActivityDate=!!challenge&&/^\d{4}-\d{2}-\d{2}$/.test(date)&&date>=challenge.starts_on&&date<=challenge.ends_on&&date<=today()
 const candidate={id:edit||'preview',rule_id:ruleId,activity_date:date,quantity:Number(quantity),group_member_ids:groupIds}
 const automaticRows=useMemo(()=>automaticBonusRows(activities,automaticRules,rules),[activities,automaticRules,rules])
 const automaticTotal=useMemo(()=>automaticRows.reduce((s,b)=>s+b.points,0),[automaticRows])
 const automaticWeekly=useMemo(()=>automaticRows.filter(b=>weekStart(b.activity_date)===week).reduce((s,b)=>s+b.points,0),[automaticRows,week])
 const groupRows=useMemo(()=>groupBonusRows(activities,bonusPoints,bonusMin,bonusLimit),[activities,bonusPoints,bonusMin,bonusLimit])
 const groupTotal=useMemo(()=>groupRows.reduce((sum,b)=>sum+b.points,0),[groupRows])
 const groupWeekly=useMemo(()=>groupBonus(weekActivities,bonusPoints,bonusMin,bonusLimit),[weekActivities,bonusPoints,bonusMin,bonusLimit])
 const sportScores=useMemo(()=>scoreBreakdown(activities,rules),[activities,rules])
 const activityTotal=useMemo(()=>sportScores.reduce((s,b)=>s+b.points,0),[sportScores])+groupTotal
 const weeklyDetails=useMemo(()=>new Map(sportScores.filter(b=>b.week===week).map(b=>[b.rule_id,b])),[sportScores,week])
 const activityWeekly=useMemo(()=>Array.from(weeklyDetails.values()).reduce((s,b)=>s+b.points,0),[weeklyDetails])+groupWeekly
 const preview=useMemo(()=>{
   if(tab!=='Activités'||!dataReady||!activeRule||!validActivityDate||!validQuantity||!groupValid)return null
   const after=[...activities.filter(a=>a.id!==candidate.id),candidate]
   const nextGroupTotal=groupBonus(after,bonusPoints,bonusMin,bonusLimit)
   return {groupDelta:nextGroupTotal-groupTotal,delta:scoreBreakdown(after,rules).reduce((s,b)=>s+b.points,0)+nextGroupTotal-activityTotal+automaticBonusRows(after,automaticRules,rules).reduce((s,b)=>s+b.points,0)-automaticTotal}
 },[tab,dataReady,activeRule,date,validActivityDate,validQuantity,groupValid,activities,edit,ruleId,quantity,groupIds,rules,bonusPoints,bonusMin,bonusLimit,groupTotal,activityTotal,automaticRules,automaticTotal])
 const weeklyRows=useMemo(()=>rules.map(r=>({rule:r,quantity:weeklyDetails.get(r.id)?.quantity??0,points:weeklyDetails.get(r.id)?.points??0})).filter(row=>row.quantity>0),[rules,weeklyDetails])
 const sortedBonusHistory=useMemo(()=>[...bonusActivities,...automaticRows,...groupRows].sort((a,b)=>b.activity_date.localeCompare(a.activity_date)||a.id.localeCompare(b.id)),[bonusActivities,automaticRows,groupRows])

 // Invalidate the current screen after a successful write, even if the user navigated during the request.
 const mutate=(fn:()=>Promise<unknown>,message:string)=>run(async()=>{const uid=session?.user.id;await fn();if(userScope.current===uid){if(message==='Inscription effectuée.')await loadChallenges();if(userScope.current!==uid)return;if(currentNoticeScope.current===noticeScope)Success(message);DataRevision(v=>v+1)}})
 async function save(e:React.FormEvent){e.preventDefault();if(!db||!session||participantBusy||!dataReady||!member||!(edit?canEdit:canAdd)||!validQuantity||!validActivityDate||!groupValid||!activeRule)return;await mutate(async()=>{const data={challenge_id:cid,user_id:session.user.id,rule_id:ruleId,activity_date:date,quantity:Number(quantity),group_member_ids:groupIds};must(edit?await db!.from('activities').update(data).eq('id',edit).eq('challenge_id',cid).eq('user_id',session.user.id).select('id').single():await db!.from('activities').insert(data).select('id').single());Edit('');Q('');clearGroup()},'Activité enregistrée.')}
 useEffect(()=>{HistoryLimit(10);BonusHistoryLimit(10)},[cid,session?.user.id,tab])
 useEffect(()=>{HistoryLimit(10)},[historyRule,historyWeek,week])
 const [rankMode,RankMode]=useState('total'),[rankView,RankView]=useState<'top'|'near'|'all'>('top'); const ranking=(list:Rank[],personal=false)=><Ranking competition={challenge?.visual_style==='chrono'} rows={list} mode={rankMode} display={rankView} ownId={personal?session?.user.id:team?.id} teamRanking={!personal} onProfile={member||isAdmin?(personal?openProfile:openTeamProfile):undefined} onShowOwn={()=>RankView('near')}/>
 const ruleTable=(rs:Rule[])=><div className="scroll"><table><thead><tr><th>Activité</th><th>1 point /</th><th>Quota hebdomadaire</th><th>Au-delà</th></tr></thead><tbody>{orderSports(rs).map(r=><tr key={r.id}><td><span className="sport-name"><SportIcon label={r.label}/>{r.label}</span></td><td>{fmt(r.units_per_point)} {r.unit}</td><td>{r.full_rate_limit===null?'Non défini':fmt(r.full_rate_limit)+' '+r.unit}</td><td>{r.full_rate_limit===null?'-':fmt(r.excess_rate*100)+' %'}</td></tr>)}</tbody></table></div>
 return <div className={(page==='challenge'&&session&&!flow&&!recovery&&challenge)||seasonalPalette?'event-app event-theme-scope':'event-app'} data-event-theme={page==='challenge'&&session&&!flow&&!recovery&&challenge?effectiveEventTheme(challenge.visual_theme,calendarDate):seasonalPalette} data-event-style={page==='challenge'&&session&&!flow&&!recovery&&challenge?challenge.visual_style??'standard':undefined}><header><div className="header-inner"><div className="header-left"><button type="button" className="brand-button" aria-label="Accueil général ZeChallenge sportif" onClick={()=>{if(flow==='checking')return;if(flow==='feedback'){continueAuth();return}if(flow){dismissEvent();dismissTeam();dismissBonus()}AuthFeedback(null);Page("home")}}><Brand/></button>{session&&!recovery&&!flow&&page!=='home'&&<label className="edition-picker header-edition"><span>Édition</span><select aria-label="Édition" value={cid} onChange={e=>{SC(e.target.value);Tab('Accueil');Page('challenge')}}><option value="" disabled>Sélectionner</option>{visibleChallenges.filter(c=>tab!=='Administration'||isAdmin||managedIds.includes(c.id)).map(c=><option key={c.id} value={c.id}>{editionOptionLabel(c,isAdmin||managedIds.includes(c.id))}</option>)}</select></label>}</div><div className="header-actions"><button type="button" className="icon-button outline" aria-label={theme==='dark'?'Activer le mode clair':'Activer le mode sombre'} title={theme==='dark'?'Mode clair':'Mode sombre'} onClick={toggle}><Glyph name={theme==='dark'?'sun':'moon'}/></button>{session&&!flow&&<button type="button" className="outline" onClick={()=>Page('account')}>Mon compte</button>}{session?<button className="outline logout" aria-label="Déconnexion" onClick={()=>run(async()=>{const {error}=await db!.auth.signOut();if(error)throw error;Page("home")})}><Glyph name="logout" size={18}/><span>Déconnexion</span></button>:db&&!recovery?<button className="outline login" onClick={()=>{M("login");AuthFeedback(null);AuthDetail('');Page("challenge")}}>Connexion</button>:null}</div></div></header><main>{page==='challenge'&&session&&!flow&&!recovery&&challenge&&<EventStyleHeader event={challenge} today={today()}/>}{flow==='checking'&&<section className="auth-feedback" role="status">Vérification du courriel…</section>}{flow==='feedback'&&<section className={'auth-feedback '+(authFeedback==='confirmed'?'auth-feedback-success':'')} role={authFeedback==='invalid'?'alert':'status'}><div className="auth-feedback-icon"><Glyph name={authFeedback==='confirmed'?'check':'activity'} size={30}/></div><div><h2>{authFeedback==='confirmed'?'Courriel confirmé!':authFeedback==='invalid'?'Lien de confirmation invalide ou expiré':'Vérification du courriel'}</h2><p>{authFeedback==='confirmed'?'Ton compte est prêt. Bienvenue sur ZeChallenge sportif!':authFeedback==='invalid'?'Ce lien ne peut plus être utilisé. Si ton compte est déjà confirmé, connecte-toi. Sinon, contacte le responsable du site.':'Connecte-toi pour vérifier que ton compte est actif. Si tu ne parviens pas à confirmer ton compte, contacte le responsable du site.'}</p><div className="admin-actions"><button type="button" onClick={continueAuth}>{session?'Continuer':'Se connecter'}</button></div></div></section>}{!flow&&notice&&(!notice.scope||notice.scope===noticeScope)&&<p className="notice" role="status">{notice.text}</p>}{ready&&pendingEvent&&!recovery&&page==='challenge'&&(flow==='event'||(!session&&!flow))&&(session?(contextError||contextOwner!==session.user.id||knownEventId?<section className="team-invitation-notice">{contextError?<p role="alert">{contextError} <button className="link" onClick={()=>void loadChallenges().catch(safe)}>Réessayer</button></p>:<p role="status">Accès à l’événement…</p>}<button className="link" onClick={()=>{dismissEvent();Page('home')}}>Fermer</button></section>:<EventInviteClaim calendarDate={calendarDate} key={session.user.id+'|'+pendingEvent.event+'|'+pendingEvent.code} invitation={pendingEvent} onDismiss={()=>{dismissEvent();Page('home')}} onJoined={joinedEvent} onExisting={existingEvent}/>):<p className="notice">Connecte-toi ou crée un compte pour rejoindre l’événement. <button className="link" onClick={()=>{dismissEvent();Page('home')}}>Annuler</button></p>)}{ready&&pendingTeam&&!recovery&&page==='challenge'&&(flow==='team'||(!session&&!flow&&!pendingEvent))&&(session?<TeamInviteClaim key={session.user.id+'|'+pendingTeam.edition+'|'+pendingTeam.code} invitation={pendingTeam} onDismiss={()=>{dismissTeam();Page('home')}} onJoined={joinedTeam}/>:<p className="notice">Connecte-toi ou crée un compte pour rejoindre l’équipe. <button type="button" className="link" onClick={dismissTeam}>Annuler l’invitation</button></p>)}{ready&&pendingBonus&&!recovery&&page==='challenge'&&(flow==='bonus'||(!session&&!flow&&!pendingEvent&&!pendingTeam))&&(session?<BonusClaim key={session.user.id+'|'+pendingBonus} token={pendingBonus} onDismiss={()=>{dismissBonus();Page('home')}} onClaimed={claimedBonus}/>:<p className="notice">Connecte-toi pour ajouter ton activité bonus.</p>)}{page==='help'?<HelpCenter onBack={closeHelp}/>:flow?null:page==='privacy'?<PrivacyPolicy onBack={()=>Page(session?'account':'home')}/>:!ready?<p>Chargement…</p>:page==='account'&&session&&!recovery?<AccountPrivacy key={session.user.id} email={session.user.email??''} accountName={profile} onRenamed={name=>{if(userScope.current===session.user.id){Profile(name);DataRevision(v=>v+1)}}} onBack={()=>Page('challenge')} onPolicy={()=>Page('privacy')} onEdition={id=>void run(async()=>{const uid=session.user.id;await loadChallenges(id);if(userScope.current===uid){Tab('Accueil');Page('challenge')}})} suspended={suspended}/>:page==='home'&&!recovery?<><Landing content={home} connected={!!session} name={session&&contextOwner===session.user.id?profile:undefined} onContinue={()=>{M('signup');AuthFeedback(null);AuthDetail('');Page('challenge')}} onDiscover={()=>document.getElementById('discover-events')?.scrollIntoView({behavior:'smooth'})}/><div id="event-portal"><EventPortal calendarDate={calendarDate} key={session?.user.id??'guest'} contextLoading={!!session&&contextOwner!==session.user.id&&!contextError} contextError={contextError} onContextRetry={()=>void loadChallenges().catch(safe)} beforeFinished={<LandingVideo content={home}/>} connected={!!session} mine={session?visibleChallenges.filter(c=>c.enrolled):[]} onOpen={openEvent} onInvite={invitation=>{if(session&&invitation.event&&!invitation.code&&visibleChallenges.some(c=>c.id===invitation.event&&c.access_mode!=='private'))openEvent(invitation.event);else inviteEvent(invitation)}} revision={dataRevision}/></div>{hasManagement&&<button className="outline" onClick={()=>{if(!isAdmin&&!managedIds.includes(cid)&&managedIds.length)SC(managedIds[0]);Page('challenge');Tab('Administration')}}>Administration des événements</button>}</>:!db?<><section className="hero"><small>VERSION DE PRÉVISUALISATION</small><h1>Toutes les activités comptent.</h1><p>Connecte Supabase pour activer les comptes, les équipes et les classements. Aucun score n'est enregistré dans cette prévisualisation.</p></section><section><h2 className="section-title section-title-blue"><Glyph name="rules"/>Barèmes provisoires</h2>{ruleTable(demoRules)}</section></>:!session||recovery?<section className="auth"><div className="auth-kicker"><BrandBolt size={18}/> TON CHALLENGE COMMENCE ICI</div><h1>{recovery?'Nouveau mot de passe':authFeedback==='waiting'?'Confirmation du compte':mode==='signup'?'Créer un compte':mode==='reset'?'Réinitialiser le mot de passe':'Bienvenue!'}</h1>{authFeedback==='waiting'&&!recovery?<div className="auth-confirmation"><div className="auth-feedback-icon"><Glyph name="check" size={30}/></div><h2>Vérifie ta boîte de réception</h2><p>Si une confirmation est nécessaire, un courriel a été envoyé à l’adresse ci-dessous. Clique sur le lien de confirmation pour revenir sur ZeChallenge.</p><label>Adresse courriel<input type="email" value={email} onChange={e=>E(e.target.value)} autoComplete="email"/></label><p className="sub">Vérifie aussi tes courriels indésirables. Le lien est utilisable une seule fois.</p>{authDetail&&<p role="status" className="notice">{authDetail}</p>}<form onSubmit={verifyEmailCode}><label>Tu as reçu un code de confirmation?<input inputMode="numeric" autoComplete="one-time-code" value={otp} onChange={e=>OTP(e.target.value.replace(/[^0-9]/g,'').slice(0,10))} placeholder="Code reçu par courriel"/></label><button className="outline" disabled={busy||!email.trim()||!/^\d{6,10}$/.test(otp)}>Confirmer le code</button></form><button type="button" className="link" onClick={continueAuth}>Retour à la connexion</button></div>:<><form onSubmit={auth}>{mode==='signup'&&!recovery&&<label>Nom affiché<input required maxLength={60} value={name} onChange={e=>N(e.target.value)}/></label>}{!recovery&&<label>Courriel<input type="email" required value={email} onChange={e=>E(e.target.value)}/></label>}{(mode!=='reset'||recovery)&&<label>Mot de passe<input type="password" required minLength={8} value={password} onChange={e=>P(e.target.value)} autoComplete={mode==='signup'||recovery?'new-password':'current-password'}/></label>}{mode==='signup'&&!recovery&&<p className="sub">En créant un compte, tu peux consulter la <button type="button" className="link" onClick={()=>Page('privacy')}>politique de confidentialité</button> et comprendre le partage de tes activités.</p>}<button disabled={busy}>{recovery?'Modifier':mode==='signup'?'S’inscrire':mode==='reset'?'Envoyer le lien':'Se connecter'}</button></form>{!recovery&&<div className="links"><button onClick={()=>M(mode==='login'?'signup':'login')}>{mode==='login'?'Créer un compte':'Connexion'}</button><button onClick={()=>M('reset')}>Mot de passe oublié</button></div>}</>}</section>:<><div className="toolbar member-toolbar"><div className="member-toolbar-top"><div className="member-edition-context"><small className="eyebrow">{enrolled?'ESPACE PARTICIPANT':'ÉVÉNEMENT'}</small>{challenge&&<><span className="member-edition-emblem"><Medal icon={challenge.emblem??'trophy:neutral'} size={32} showTitle={false}/></span><strong>{challenge.name}</strong>{tab==='Activités'&&(challenge.status==='closed'||challenge.archived)&&<Status status="closed"/>}<span className="member-edition-separator" aria-hidden="true">-</span><span className="member-edition-dates">{formatDateRange(challenge.starts_on,challenge.ends_on)}</span></>}</div>{challenge&&showEditionStatus(challenge,canManage)&&!((tab==='Accueil'||tab==='Activités')&&(challenge.status==='closed'||challenge.archived))&&<div className="member-edition-status"><Status status={challenge.status} archived={challenge.archived}/></div>}</div>{!enrolled&&challenge?.motto?.trim()&&<p className="member-event-motto">{challenge.motto}</p>}{enrolled&&<><div className="member-toolbar-intro"><h1>Bonjour{(dataReady?member?.display_name:undefined)||profile?" "+((dataReady?member?.display_name:undefined)||profile):""}!</h1><p className="sub">{challenge?.motto?.trim()||'Toutes les activités comptent.'}</p></div><div className="member-toolbar-right"><div className="greeting-actions">{dataReady&&member&&<button className="outline" onClick={()=>openProfile(session.user.id)}>Mon profil</button>}{dataReady&&member&&canAdd&&!suspended&&<button onClick={()=>{Edit('');Q('');clearGroup();Tab('Activités')}}><Glyph name="plus" size={18}/> Ajouter une activité</button>}</div></div></>}</div>{(enrolled||hasManagement)&&<MainNav tab={tab==='Profil équipe'?'Classements':tab} isAdmin={hasManagement} restricted={restrictedPreview} onChange={next=>{if(restrictedPreview&&next!=='Administration'&&next!=='Accueil'){Tab('Accueil');Msg('Inscris-toi à cet événement pour consulter ses données.');return}if(next==='Administration'&&!isAdmin&&!managedIds.includes(cid)&&managedIds.length)SC(managedIds[0]);Tab(next)}}/>}{tab==='Administration'?hasManagement&&(canManage||isAdmin)?<Suspense fallback={<p role="status">Chargement de l’administration…</p>}><AdminPanel key={session.user.id+'|'+isAdmin+'|'+cid} cid={cid} userId={session.user.id} week={week} globalAdmin={isAdmin} editions={visibleChallenges} onDraftCreated={async id=>{await loadChallenges(id);SC(id);Tab('Administration');Page('challenge')}} onHomeSaved={loadHome} onChange={async()=>{await loadChallenges();DataRevision(v=>v+1)}}/></Suspense>:<section><h2>Gestion des événements</h2><p>Sélectionnez un événement attribué à votre compte.</p><button className="outline" onClick={()=>Tab('Accueil')}>Retour à l’accueil</button></section>:suspended&&contextOwner===session.user.id?<section><h2>Compte suspendu</h2><p>Contacte le responsable du site pour réactiver ton compte.</p></section>:!challenge?<section>{contextError?<p role="alert">{contextError} <button className="link" onClick={()=>void loadChallenges().catch(safe)}>Réessayer</button></p>:contextOwner!==session.user.id?<p role="status">Chargement des événements…</p>:<Empty title="Aucun challenge publié" description="Une édition sera disponible dès sa publication."/>}</section>:!enrolled?<section className="edition-intro-card"><div className="edition-intro-heading"><div className="event-card-heading"><Medal icon={challenge.emblem??'trophy:neutral'} size={48} showTitle={false}/><h2>{challenge.name}</h2></div>{finished&&<Status status="closed"/>}</div><p className="sub">{formatDateRange(challenge.starts_on,challenge.ends_on,' au ')}{challenge.participant_count!=null?' · '+fmt(challenge.participant_count)+' participant'+(challenge.participant_count===1?'':'s'):''}</p>{challenge.description?.trim()&&<p>{challenge.description}</p>}{challenge.has_regulation&&challenge.access_mode!=='private'&&challenge.outsider_preview!==false&&challenge.listed!==false&&challenge.status!=='draft'&&<EventRegulation key={challenge.id} id={challenge.id} revision={dataRevision}/>}<p>{canEnroll?'Inscris-toi pour accéder aux activités, classements et autres fonctionnalités du challenge.':challenge.status==='draft'?'Cette édition n’est pas encore publiée.':finished?'Cette édition est clôturée.':challenge.registration_open===false?'Les inscriptions sont fermées.':challenge.access_mode==='private'?'Une invitation est nécessaire pour rejoindre cet événement.':'Les inscriptions sont indisponibles.'}</p><div className="admin-actions">{canEnroll&&<button type="button" disabled={busy} onClick={()=>mutate(async()=>must(await db!.rpc('enroll',{p_challenge:cid})),'Inscription effectuée.')}>M’inscrire à cette édition</button>}<button type="button" className="outline" onClick={()=>Page('home')}>Retour aux événements</button></div></section>:<>{tab==='Accueil'&&<section className="edition-intro-card"><div className="edition-intro-heading"><div className="event-card-heading"><Medal icon={challenge.emblem??'trophy:neutral'} size={48} showTitle={false}/><h2>{challenge.name}</h2></div>{(challenge.status==='closed'||challenge.archived)&&<Status status="closed"/>}</div>{challenge.description?.trim()&&<p>{challenge.description}</p>}{challenge.has_regulation&&<EventRegulation key={challenge.id} id={challenge.id} revision={dataRevision}/>}</section>}{!dataReady&&<p className={dataError?'admin-error':'sub'} role={dataError?'alert':'status'}>{dataError|| (loading?'Chargement de l’édition…':'Données non chargées.')} <button className="link" disabled={loading} onClick={()=>run(()=>refresh(cid))}>Réessayer</button></p>}{dataReady&&!member&&<section><h2 className="section-title section-title-green"><Glyph name="plus"/>Participer au challenge</h2>{canEnroll?<button disabled={participantBusy} onClick={()=>mutate(async()=>must(await db!.rpc('enroll',{p_challenge:cid})),'Inscription effectuée.')}>M’inscrire à cette édition</button>:<p>{challenge.status==='draft'?'Cette édition n’est pas encore publiée.':challenge.archived||challenge.status==='closed'?'Cette édition est clôturée.':'La date de fin de cette édition est passée ('+challenge.ends_on+'). Les inscriptions sont fermées.'}</p>}</section>}{tab==='Accueil'&&dataReady&&member&&<>{refreshError&&<p role="alert" className="admin-error">{refreshError} <button type="button" className="link" onClick={()=>run(()=>refreshRankings(cid,true))}>Réessayer</button></p>}<div className="metrics"><section className="hero score-card"><div className="metric-top"><small>{challenge.visual_style==='journal'?'Mes points':'POINTS CUMULÉS'}</small><Glyph name="bolt" size={24}/></div><div className="score-value">{viewReady&&dashboard?.points!=null?fmt(Number(dashboard.points)):'-'}<span> pts</span></div>{viewReady&&dashboard?.daily_points!=null&&<p className="daily-change" title="Points attribués aux activités et bonus datés d’aujourd’hui, heure de Montréal">{dailyPoints(dashboard.daily_points)}</p>}{canAdd&&!suspended&&<button className="hero-action" onClick={()=>{Edit('');Q('');clearGroup();Tab('Activités')}}><Glyph name="plus" size={18}/> Ajouter une activité</button>}</section><section className="metric-card metric-week"><div className="metric-top"><small>{challenge.visual_style==='journal'?'Mon classement':'CLASSEMENT INDIVIDUEL'}</small><Glyph name="trophy"/></div><div className="metric-value">{viewReady&&dashboard?.rank!=null?dashboard.rank:"-"}{viewReady&&dashboard?.participant_count!=null&&<span> / {dashboard.participant_count}</span>}</div>{viewReady&&dashboard?.rank_change!=null&&<p className={"daily-change "+(Number(dashboard.rank_change)>0?"chrono-rank-up":Number(dashboard.rank_change)<0?"chrono-rank-down":"chrono-rank-stable")} title="Comparaison avec le classement de référence du jour">{dailyRank(dashboard.rank_change)}</p>}<button className="outline" onClick={()=>{RankMode("total");Tab("Classements")}}>Classement</button></section><section className="metric-card metric-team"><div className="metric-top"><small>{challenge.visual_style==='journal'?'Mon équipe':'MON ÉQUIPE'}</small>{team?<Medal icon={team.emblem??"team:neutral"} size={32}/>:<Glyph name="team"/>}</div><h2>{team?.name??'Sans équipe'}</h2>{viewReady&&team&&dashboard?.team?.team_id===team.id&&<><div className="metric-value team-score">{fmt(Number(dashboard.team.points))}<span> pts</span></div>{dashboard.team.daily_points!=null&&<p className="daily-change">{dailyPoints(dashboard.team.daily_points)}</p>}{dashboard.team.rank!=null&&<p>{dashboard.team.rank} / {dashboard.team.team_count} équipes{dashboard.team.rank_change!=null&&<><br/>{dailyRank(dashboard.team.rank_change)}</>}</p>}</>}{!team&&<p>Rejoins une équipe pour jouer ensemble.</p>}<button className="outline" onClick={()=>Tab('Équipe')}>Mon équipe</button></section></div><div className="dashboard-achievements"><article className="dashboard-achievement"><span className="achievement-icon"><Glyph name="trophy" size={24}/></span><div><small>Quotas atteints</small><strong>{(viewReady?dashboard?.quota_count:null)??"-"}</strong></div></article><article className="dashboard-achievement reward"><span className="achievement-icon"><Glyph name="bolt" size={24}/></span><div><div className="bonus-card-heading"><small>Points bonus</small><button type="button" className="link bonus-shortcut" onClick={goToBonuses}>Voir les bonus</button></div><strong>{viewReady&&dashboard?.bonus_total!=null?'+'+fmt(Number(dashboard.bonus_total)):'-'} pts</strong></div></article></div>{viewReady&&<FeaturedEvents bonuses={dashboard?.featured_bonuses??[]} today={today()} onRules={goToBonuses}/>}{finished&&<SportRecap key={session.user.id+'|'+cid+'|final'} event={challenge} final revision={dataRevision} participantName={member?.display_name??profile}/>}<SportRecap key={session.user.id+'|'+cid+'|weekly|'+finished} event={challenge} defaultOpen={!finished} revision={dataRevision}/><ActivityFeed key={session.user.id+'|'+cid} cid={cid} revision={dataRevision} archived={challenge.archived} rows={viewReady?dashboard?.activity_feed:undefined} userId={session.user.id} loading={!viewReady&&!refreshError} error={!!refreshError} onRetry={()=>run(()=>refreshRankings(cid,true))} onProfile={openProfile} onTeam={id=>id===team?.id?Tab('Équipe'):openTeamProfile(id)}/></>}{tab==='Profil équipe'&&dataReady&&(teamProfileId?<Suspense fallback={<p role="status">Chargement du profil d’équipe…</p>}><TeamProfile onFinalRanking={()=>{RankMode('total');Tab('Classements')}} key={session.user.id+'|'+cid+'|'+teamProfileId+'|'+dataRevision} cid={cid} teamId={teamProfileId} week={week} currentWeek={weekStart(today())} finished={finished} onWeek={d=>W(weekStart(d))} onProfile={openProfile} onBack={()=>Tab('Classements')} own={team?.id===teamProfileId} onOwn={()=>Tab('Équipe')}/></Suspense>:<section><p>Choisis une équipe dans le classement.</p><button type="button" className="outline" onClick={()=>Tab('Classements')}>Voir les classements</button></section>)}{tab==='Profil'&&dataReady&&<Suspense fallback={<p role="status">Chargement du profil…</p>}><ParticipantProfile key={session.user.id+'|'+cid+'|'+(profileId||session.user.id)+'|'+dataRevision} cid={cid} plannedEnd={challenge?.ends_on} userId={profileId||session.user.id} week={week} viewerId={session.user.id} onVisibilityChanged={()=>{if(userScope.current===session.user.id)DataRevision(v=>v+1)}} onRenamed={name=>{if(userScope.current===session.user.id){if(scope.current===key)Member(old=>old?{...old,display_name:name}:old);DataRevision(v=>v+1)}}}/></Suspense>}{tab==='Activités'&&dataReady&&<>{refreshError&&<p role="alert" className="admin-error">{refreshError} <button type="button" className="link" onClick={()=>run(()=>refreshRankings(cid,true))}>Réessayer</button></p>}<section className="activity-form"><h2 className="section-title section-title-green"><Glyph name="activity"/> {edit?'Modifier une activité':'Ajouter une activité'}</h2>{dataReady&&member&&(edit?canEdit:canAdd)?<form onSubmit={save}><div className="fields"><label><span className="sport-name"><SportIcon label={activeRule?.label??''}/> Activité</span><select required value={ruleId} onChange={e=>RI(e.target.value)}>{rules.map(r=><option key={r.id} value={r.id}>{r.label}</option>)}</select></label><label>Date<input type="date" required min={challenge.starts_on} max={today()<challenge.ends_on?today():challenge.ends_on} value={date} onChange={e=>D(e.target.value)}/></label><label>Quantité ({activeRule?.unit})<input type="number" min="0.0001" max="1000000" step="any" required value={quantity} onChange={e=>Q(e.target.value)}/></label></div>{activeRule&&intensityDescription(activeRule.label)&&<p className="intensity-help">{intensityDescription(activeRule.label)} Utilise le barème spécifique du sport s’il existe, sans double déclaration.</p>}{(team||originalGroupIds.length>0)&&<fieldset className="group-field"><legend>Activité en groupe</legend><div className="group-peers">{!viewReady&&<p className="sub">Chargement des coéquipiers…</p>}{peers.map(p=><label key={p.id} className="check-label"><input type="checkbox" checked={groupIds.includes(p.id)} disabled={!groupIds.includes(p.id)&&groupIds.length>=50} onChange={e=>GroupIds(old=>e.target.checked?[...new Set([...old,p.id])]:old.filter(id=>id!==p.id))}/>{p.name}</label>)}{historicalPeers.map((id,i)=><label key={id} className="check-label"><input type="checkbox" checked onChange={()=>GroupIds(old=>old.filter(x=>x!==id))}/>Ancien coéquipier {i+1}</label>)}{viewReady&&!peers.length&&!historicalPeers.length&&<p className="sub">Aucun autre coéquipier disponible.</p>}</div>{preview&&preview.groupDelta>0&&<div><EarnedBonusTags bonuses={[{title:'Bonus de groupe',points:preview.groupDelta}]}/></div>}</fieldset>}{preview&&<div className="notice"><strong>{edit?'Variation du total':'Points supplémentaires'} : {preview.delta>0?'+':''}{fmt(preview.delta)} pts</strong>{automaticRules.some(r=>r.enabled&&r.criterion==='team_points')&&<small>Les bonus collectifs sont recalculés après enregistrement.</small>}</div>}<button className="primary-action" disabled={participantBusy||!activeRule||!validQuantity||!validActivityDate||!groupValid}><Glyph name="check" size={18}/> Enregistrer l’activité</button>{edit&&<button type="button" className="outline" onClick={()=>{Edit('');Q('');clearGroup()}}>Annuler</button>}</form>:<p>Inscription et édition ouverte requises.</p>}</section>{member&&<section><h2 className="section-title section-title-green"><Glyph name="activity"/>Détail des points hebdomadaires</h2><label>Semaine (lundi)<input type="date" value={week} onChange={e=>{if(e.target.value)W(weekStart(e.target.value))}}/></label>{!weeklyRows.length&&<p className="sub">Aucune activité enregistrée cette semaine.</p>}<div className="weekly-grid">{weeklyRows.map(({rule:r,quantity:q,points:p})=><article key={r.id} className={'sport-progress'+(dataReady&&q>0&&((r.full_rate_limit!=null&&q>=Number(r.full_rate_limit))||(r.weekly_points_cap!=null&&p>=Number(r.weekly_points_cap)))?' sport-quota-complete':'')}><div className="sport-top"><strong className="sport-name"><SportIcon label={r.label}/>{r.label}</strong><strong className="sport-points">{fmt(p)} pts</strong></div><p>{fmt(q)} {r.unit}{r.full_rate_limit!=null?' / '+fmt(r.full_rate_limit)+' '+r.unit:''}</p>{r.full_rate_limit!=null?<><Progress value={q} limit={Number(r.full_rate_limit)} label={'Progression du quota hebdomadaire : '+r.label}/><small className={q>0&&q>=Number(r.full_rate_limit)?'quota-reached-label':undefined}>{q>0&&q>=Number(r.full_rate_limit)?<><Glyph name="check" size={14}/> Quota atteint</>:fmt(Math.max(0,Number(r.full_rate_limit)-q))+' '+r.unit+' avant le quota'}</small></>:<small>Sans quota hebdomadaire</small>}{q>0&&r.weekly_points_cap!=null&&p>=Number(r.weekly_points_cap)&&<small className="cap-label quota-reached-label"><Glyph name="check" size={14}/> Plafond de points atteint</small>}</article>)}</div>{groupWeekly>0&&<p>Bonus de groupe : +{fmt(groupWeekly)} pts</p>}{bonusWeekly>0&&<p>Activités bonus : +{fmt(bonusWeekly)} pts</p>}{automaticWeekly>0&&<p>Bonus automatiques : +{fmt(automaticWeekly)} pts</p>}<p>Total : <strong>{fmt(activityWeekly+bonusWeekly+automaticWeekly)} pts</strong></p></section>}<section><div className="section-heading"><h2 className="section-title section-title-green"><Glyph name="activity"/>{challenge.visual_style==='journal'?'Mon journal de séances':'Mes activités'}</h2><span className="count-chip">{activities.length+bonusActivities.length}</span></div>{activities.length>0&&<div className="history-filters"><label>Filtrer par sport<select value={historyRule} onChange={e=>HistoryRule(e.target.value)}><option value="">Tous les sports</option>{rules.map(r=><option key={r.id} value={r.id}>{r.label}</option>)}</select></label><label className="check-label"><input type="checkbox" checked={historyWeek} onChange={e=>HistoryWeek(e.target.checked)}/> Semaine sélectionnée</label></div>}{visibleActivities.length===0?<Empty title={activities.length?'Aucun résultat pour ces filtres':'Aucune activité enregistrée'} description={activities.length?'Modifie les filtres pour afficher d’autres activités.':'Tes activités apparaîtront ici après enregistrement.'}/>:<div className="scroll"><table><thead><tr><th>Date</th><th>Activité</th><th>Quantité</th><th></th></tr></thead><tbody>{visibleActivities.slice(0,historyLimit).map(a=><tr key={a.id} className={viewReady&&activityAwards.some(b=>b.activity_id===a.id)?'bonus-earned-row':undefined}><td>{a.activity_date}</td><td><span className="sport-name"><SportIcon label={rules.find(r=>r.id===a.rule_id)?.label??''}/>{rules.find(r=>r.id===a.rule_id)?.label}</span>{!!a.group_member_ids?.length&&<small className="group-tag">En groupe</small>}<EarnedBonusTags bonuses={viewReady?activityAwards.filter(b=>b.activity_id===a.id):[]}/></td><td>{fmt(a.quantity)} {rules.find(r=>r.id===a.rule_id)?.unit}</td><td>{dataReady&&canEdit&&<><button disabled={participantBusy} className="link" onClick={()=>{Edit(a.id);D(a.activity_date);RI(a.rule_id);Q(String(a.quantity));GroupIds(a.group_member_ids??[])}}>Modifier</button><button className="link danger" disabled={participantBusy} onClick={()=>{if(confirm('Supprimer cette activité?'))mutate(async()=>must(await db!.from('activities').delete().eq('id',a.id).eq('challenge_id',cid).eq('user_id',session.user.id).select('id').single()),'Activité supprimée.')}}>Supprimer</button></>}</td></tr>)}</tbody></table></div>}{visibleActivities.length>historyLimit&&<div className="profile-load-more"><button type="button" className="outline" onClick={()=>HistoryLimit(v=>v+10)}>Charger plus</button><small>{Math.min(historyLimit,visibleActivities.length)} / {visibleActivities.length} activités</small></div>}</section><section><div className="section-heading bonus-history-heading"><h2 className="section-title section-title-gold"><Glyph name="bolt"/>Mes activités bonus</h2><button type="button" className="link bonus-shortcut" onClick={goToBonuses}>Voir les bonus</button></div>{sortedBonusHistory.length>0?<div className="scroll"><table><thead><tr><th>Date</th><th>Bonus</th><th>Points</th></tr></thead><tbody>{sortedBonusHistory.slice(0,bonusHistoryLimit).map(b=><tr key={b.id}><td>{b.activity_date}</td><td>{b.title}</td><td>+{fmt(b.points)} pts</td></tr>)}</tbody></table></div>:<p>Aucun bonus obtenu pour le moment.</p>}{sortedBonusHistory.length>bonusHistoryLimit&&<div className="profile-load-more"><button type="button" className="outline" onClick={()=>BonusHistoryLimit(v=>v+10)}>Charger plus</button><small>{Math.min(bonusHistoryLimit,sortedBonusHistory.length)} / {sortedBonusHistory.length} bonus</small></div>}</section></>}{tab==='Classements'&&dataReady&&<>
  {refreshError&&<p role="alert" className="admin-error">{refreshError}</p>}
  <div className="ranking-filters">
    <div className="ranking-mode-tabs" role="group" aria-label="Classer par">{[['total','Général'],['week','Hebdomadaire'],['quotas','Quotas']].map(([value,label])=><button key={value} type="button" className="outline" aria-pressed={rankMode===value} onClick={()=>RankMode(value)}>{label}</button>)}</div>
    <label>Semaine (lundi)<input type="date" value={week} onChange={e=>{if(e.target.value)W(weekStart(e.target.value))}}/></label>
    <button type="button" className="outline ranking-refresh" title="Actualiser les classements" aria-label="Actualiser les classements" disabled={busy||loading} onClick={()=>run(()=>refreshRankings(cid,true))}>
      <Glyph name="refresh" size={18}/>
    </button>
  </div>
  <div className="ranking-display-filters"><small>Afficher</small><div className="ranking-mode-tabs ranking-display-tabs" role="group" aria-label="Affichage du classement">{([['top','Top 10'],['near','Autour de moi'],['all','Tous']] as const).map(([value,label])=><button key={value} type="button" className="outline" aria-pressed={rankView===value} onClick={()=>RankView(value)}>{label}</button>)}</div></div>
  <section><h2 className="section-title section-title-gold"><Glyph name="trophy"/>Classement individuel</h2>{viewReady?ranking(individual,true):<p className="sub">{refreshError?'Classement indisponible.':'Chargement du classement…'}</p>}</section><section><h2 className="section-title section-title-blue"><Glyph name="team"/>Classement par équipe</h2>{challenge.team_scoring==='average'&&<p>Moyenne des points des membres, à laquelle s’ajoutent les bonus collectifs.</p>}{viewReady?ranking(teams):<p className="sub">{refreshError?'Classement indisponible.':'Chargement du classement…'}</p>}</section></>}{tab==='Équipe'&&dataReady&&<section><h2 className="team-title section-title section-title-blue"><Glyph name="team"/>Mon équipe</h2>{team?<><TeamIdentity key={cid+'|'+team.id+'|'+(team.emblem??'')+'|'+(team.motto??'')} team={team} members={viewReady&&teamDetails?.team_id===team.id?teamDetails.members:[]} onProfile={openProfile} editable={canEdit&&challenge.ends_on>=today()} disabled={participantBusy} onSave={(emblem,motto)=>mutate(async()=>must(await db!.rpc('set_my_team_identity',{p_challenge:cid,p_emblem:emblem,p_motto:motto})),'Identité de l’équipe enregistrée.')}/><label>Semaine affichée (lundi)<input type="date" value={week} onChange={e=>{if(e.target.value)W(weekStart(e.target.value))}}/></label>{refreshError&&<p className="admin-error" role="alert">{refreshError} <button type="button" className="link" onClick={()=>run(()=>refreshRankings(cid,true))}>Réessayer</button></p>}{viewReady&&teamDetails?.team_id===team.id?<TeamOverview details={teamDetails} userId={session.user.id} onProfile={openProfile} collective={<TeamCollective details={teamDetails} week={week} currentWeek={weekStart(today())} onWeek={W} onProfile={openProfile} finished={finished} onRanking={()=>{RankMode('total');Tab('Classements')}}/>} chart={<TeamTimeline key={session.user.id+'|'+cid+'|'+team.id+'|'+dataRevision} cid={cid} teamId={team.id} finished={finished}/>}/>:<p>{refreshError?'Scores de l’équipe indisponibles.':'Chargement des scores de l’équipe…'}</p>}{canJoinTeam&&<div className="team-invite-bottom"><h3>Inviter un membre</h3><div className="invite-box"><label>Code d’invitation<input readOnly value={team.invite_code} onFocus={e=>e.target.select()}/></label><button className="outline" onClick={()=>run(async()=>{if(!navigator.clipboard)throw Error("Copie indisponible : sélectionne le code manuellement.");await navigator.clipboard.writeText(team.invite_code);Success("Code d’invitation copié.")})}><Glyph name="copy" size={18}/> Copier</button></div><TeamInviteShare key={cid+'|'+team.id+'|'+team.invite_code} edition={cid} code={team.invite_code}/><p>Le choix d’équipe est définitif pour cette édition.</p></div>}</>:dataReady&&member&&canJoinTeam?<><p>Une fois ton équipe choisie, tu ne pourras plus en changer.</p><form onSubmit={e=>{e.preventDefault();mutate(async()=>must(await db!.rpc('create_team',{p_challenge:cid,p_name:teamName})),'Équipe créée.')}}><label>Créer une équipe<input required maxLength={60} value={teamName} onChange={e=>TN(e.target.value)}/></label><button disabled={participantBusy}>Créer</button></form><hr/><form onSubmit={e=>{e.preventDefault();mutate(async()=>must(await db!.rpc('join_team',{p_challenge:cid,p_code:code})),'Équipe rejointe.')}}><label>Code d’invitation<input required value={code} onChange={e=>Code(e.target.value)}/></label><button disabled={participantBusy}>Rejoindre</button></form></>:<p>Inscris-toi au challenge pour rejoindre une équipe.</p>}</section>}{tab==='Barèmes'&&dataReady&&<section>{refreshError&&<p role="alert" className="admin-error">{refreshError} <button type="button" className="link" onClick={()=>run(()=>refreshRankings(cid,true))}>Réessayer</button></p>}<h2 className="section-title section-title-blue"><Glyph name="rules"/>Barèmes de l’édition</h2>{challenge.has_regulation&&<EventRegulation key={challenge.id} id={challenge.id} revision={dataRevision}/>}{ruleTable(rules)}<h3 className="intensity-title">Comment choisir l’intensité?</h3><div className="intensity-cards">{['Intensité faible','Intensité modérée','Intensité élevée'].map((label,i)=><article key={label} className={'intensity-card intensity-'+i}><strong>{label}</strong><p>{intensityDescription(label)}</p></article>)}</div><p>Utilise la catégorie spécifique du sport si elle existe, sans double déclaration.</p><p>Les semaines commencent le lundi. Les points sont calculés selon les barèmes configurés pour cette édition.</p><BonusCatalog automatic={automaticRules} collective={viewReady?collectiveOffers:[]} qr={viewReady?qrOffers:[]} sports={rules} groupPoints={bonusPoints} groupMinimum={bonusMin} groupLimit={bonusLimit} today={today()} closed={!!challenge.archived||challenge.status==='closed'||challenge.ends_on<today()} ready={viewReady} loading={!viewReady&&!refreshError}/></section>}</>}</>}</main><footer><div className="footer-content"><span>ZeChallenge sportif · Version {__APP_VERSION__}</span><span className="footer-separator" aria-hidden="true">·</span><button type="button" className="link" onClick={()=>Page('privacy')}>Confidentialité</button><span className="footer-separator" aria-hidden="true">·</span><button type="button" className="link" onClick={openHelp}>Aide</button></div></footer></div>
}
createRoot(document.getElementById('root')!).render(<App/>)

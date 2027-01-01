import type {
  Challenge,
  Rule,
  Activity,
  Member,
  Rank,
  Team,
  DashboardSummary,
  RankingBundle,
  Peer
} from './app-model'
import { fmt, today, dailyPoints, dailyRank, demoRules } from './app-model'
import RuleTable from './RuleTable'
import { formatDateRange, groupEventKinds } from './portal-utils.mjs'
import {
  torontoDate,
  festiveTheme,
  effectiveEventTheme,
  watchTorontoDate
} from './seasonal-theme.mjs'
import React, { lazy, Suspense, useEffect, useMemo, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import type { Session } from '@supabase/supabase-js'
import { db, redirectTo, initialAuthCallback } from './supabase'
import { authRedirect, callbackOutcome, clearAuthCallback } from './auth-flow.mjs'
import { onboardingScreen } from './onboarding-screen.mjs'
import { scoreBreakdown, weekStart, quotaState } from './scoring.mjs'
import { applyActivityChange } from './activity-history.mjs'
import { DeclarationTargets, useDeclarationTargets } from './DeclarationTargets'
import { otherActiveEvents } from './declaration-targets.mjs'
import { fetchAllRows } from './pagination.mjs'
import { readWithTimeout } from './read-timeout.mjs'
import { startVisibleRefresh, screenRefreshInterval } from './visible-refresh.mjs'
import './style.css'
import { orderSports } from './sports-order.mjs'
import { visibleEditions, showEditionStatus, editionOptionLabel } from './edition-visibility.mjs'
import { administrationAccess, managedEditionId } from './admin-utils.mjs'
import { Landing, LandingVideo, defaultHome, fetchHome } from './Landing'
import { EventPortal, EventInviteClaim } from './EventPortal'
import { EventStyleHeader } from './EventDesign'
import { eventInvitation, eventLink, clearEventLink, enrolledEventId } from './event-invite.mjs'
import type { EventInvitation } from './event-invite.mjs'
import TeamTimeline from './TeamTimeline'
import { AccountPrivacy, PrivacyPolicy } from './Privacy'
import HelpCenter from './HelpCenter'
import { EventRegulation } from './EventRegulation'
import { BonusClaim } from './BonusActivities'
import FeaturedEvents from './FeaturedEvents'
import ActivityFeed from './ActivityFeed'
import SportRecap from './SportRecap'
import { Medal } from './SuccessMedal'
import { TeamIdentity, TeamCollective } from './TeamUpgrade'
import type { BonusActivity, ClaimedBonus } from './BonusActivities'
import { bonusToken, clearBonusLink } from './bonus-utils.mjs'
import { groupBonus, groupBonusRows, intensityDescription } from './group-utils.mjs'
import { automaticBonusRows } from './automatic-bonus.mjs'
import type { AutomaticBonusRule } from './automatic-bonus.mjs'
import BonusCatalog from './BonusCatalog'
import { TeamInviteShare, TeamInviteClaim } from './TeamInvitation'
import { teamInvitation, teamInvitationLink, clearTeamInvitation } from './team-invite.mjs'
import type { CollectiveOffer } from './BonusCatalog'
import { EarnedBonusTags } from './EarnedBonusTags'
import type { ActivityBonusAward, QRBonusOffer } from './EarnedBonusTags'
import {
  Brand,
  BrandBolt,
  Empty,
  Glyph,
  MainNav,
  Progress,
  Ranking,
  Status,
  SportIcon,
  TeamDetails,
  TeamOverview,
  useTheme
} from './ui'
declare const __APP_VERSION__: string
type Page =
  | 'home'
  | 'challenge'
  | 'privacy'
  | 'account'
  | 'sport-overview'
  | 'help'
  | 'site-admin'
  | 'event-admin'
// Les interfaces plus lourdes sont chargées seulement quand leur onglet est ouvert.
const AdminPanel = lazy(() => import('./AdminPanel'))
const SiteAdminPanel = lazy(() => import('./SiteAdminPanel'))
const ProgramParticipant = lazy(() => import('./ProgramViews'))
const ParticipantProfile = lazy(() => import('./ParticipantProfile'))
const TeamProfile = lazy(() => import('./TeamProfile'))
const PersonalSportOverview = lazy(() => import('./PersonalSportOverview'))
// Composant racine : session, édition active, navigation et coordination des vues.
function App() {
  const { theme, toggle } = useTheme()
  // La date de Toronto est commune aux challenges et aux thèmes saisonniers.
  const [calendarDate, setCalendarDate] = useState(torontoDate)
  useEffect(() => watchTorontoDate({ window, document, onDate: setCalendarDate }), [])
  const seasonalPalette = festiveTheme(calendarDate)
  const [activityAwards, setActivityAwards] = useState<ActivityBonusAward[]>([])
  const [qrOffers, setQrOffers] = useState<QRBonusOffer[]>([])
  const [collectiveOffers, setCollectiveOffers] = useState<CollectiveOffer[]>([])
  const bonusJump = useRef(false)
  const [automaticRules, setAutomaticRules] = useState<AutomaticBonusRule[]>([])
  // Conserver les invitations pendant le parcours de connexion/confirmation.
  const [pendingEvent, setPendingEvent] = useState(() => eventInvitation(window.location.href))
  const [pendingTeam, setPendingTeam] = useState(() => teamInvitation(window.location.href))
  const [pendingBonus, setPendingBonus] = useState(() => bonusToken(window.location.href))
  const [bonusActivities, setBonusActivities] = useState<BonusActivity[]>([])
  const [groupIds, setGroupIds] = useState<string[]>([])
  const [profileId, setProfileId] = useState('')
  const [teamProfileId, setTeamProfileId] = useState('')
  const [page, setPage] = useState<Page>(() =>
    bonusToken(window.location.href) ||
    teamInvitation(window.location.href) ||
    eventInvitation(window.location.href)
      ? 'challenge'
      : 'home'
  )
  const [home, setHome] = useState(defaultHome)
  const helpBack = useRef<Exclude<Page, 'help'>>('home')
  const openHelp = () => {
    if (page !== 'help') {
      helpBack.current = page
      setPage('help')
      window.scrollTo(0, 0)
    }
  }
  const closeHelp = () => {
    setPage(helpBack.current)
    window.scrollTo(0, 0)
  }
  const [teamDetails, setTeamDetails] = useState<TeamDetails | null>(null)
  const [dashboard, setDashboard] = useState<DashboardSummary | null>(null)
  const [teamPeers, setTeamPeers] = useState<Peer[]>([])
  const [historyRule, setHistoryRule] = useState('')
  const [historyWeek, setHistoryWeek] = useState(false)
  const [historyLimit, setHistoryLimit] = useState(10)
  const [bonusHistoryLimit, setBonusHistoryLimit] = useState(10)
  // État de l’authentification et des formulaires du compte.
  const [session, setSession] = useState<Session | null>(null)
  const [ready, setReady] = useState(!db)
  const [recovery, setRecovery] = useState(false)
  const [authMode, setAuthMode] = useState('login')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [signupName, setSignupName] = useState('')
  const [notice, setNotice] = useState<{ text: string; scope?: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const [authFeedback, setAuthFeedback] = useState<
    'waiting' | 'confirmed' | 'invalid' | 'check' | null
  >(null)
  const [emailCode, setEmailCode] = useState('')
  const [authDetail, setAuthDetail] = useState('')
  const authHandled = useRef(false)
  // Contexte utilisateur et édition active ; les droits effectifs restent vérifiés en SQL.
  const [contextOwner, setContextOwner] = useState('')
  const [contextError, setContextError] = useState('')
  const [challenges, setChallenges] = useState<Challenge[]>([])
  const [challengeId, setChallengeId] = useState('')
  // La sélection administrative est indépendante de celle du participant.
  const [eventAdminId, setEventAdminId] = useState('')
  const [rules, setRules] = useState<Rule[]>([])
  const [activities, setActivities] = useState<Activity[]>([])
  const [membership, setMembership] = useState<Member | null>(null)
  const [team, setTeam] = useState<Team | null>(null)
  const [individual, setIndividual] = useState<Rank[]>([])
  const [teams, setTeams] = useState<Rank[]>([])
  const [adminUser, setAdminUser] = useState('')
  const [profileName, setProfileName] = useState('')
  const [tab, setTab] = useState('Accueil')
  const [ruleId, setRuleId] = useState('')
  const [activityDate, setActivityDate] = useState(today())
  const [activityQuantity, setActivityQuantity] = useState('')
  const [editingActivityId, setEditingActivityId] = useState('')
  const [teamName, setTeamName] = useState('')
  const [teamCode, setTeamCode] = useState('')
  const [selectedWeek, setSelectedWeek] = useState(weekStart(today()))
  const [suspended, setSuspended] = useState(false)
  const [moderation, setModeration] = useState<{ uid: string; ids: string[] }>({ uid: '', ids: [] })
  const isAdmin = !!session && adminUser === session.user.id
  const managedIds = moderation.uid === session?.user.id ? moderation.ids : []
  const canManage = isAdmin || managedIds.includes(challengeId)
  const visibleChallenges = visibleEditions(
    session && contextOwner === session.user.id ? challenges : [],
    isAdmin || managedIds.length > 0
  ).filter((c) => c.status !== 'draft' || isAdmin || managedIds.includes(c.id))
  const managementPage = page === 'site-admin' || page === 'event-admin'
  const {
    siteAdmin,
    eventAdmin,
    editions: managedEditions
  } = administrationAccess({
    active: !!session && contextOwner === session.user.id && !suspended,
    isAdmin,
    managedIds,
    editions: visibleChallenges
  })
  const managedId = managedEditionId(managedEditions, eventAdminId)
  const managedEdition = managedEditions.find((c) => c.id === managedId)
  useEffect(() => {
    if (page === 'event-admin' && eventAdmin && eventAdminId !== managedId)
      setEventAdminId(managedId)
  }, [page, eventAdmin, eventAdminId, managedId])
  const openManagement = (destination: 'site-admin' | 'event-admin') => {
    if (destination === 'site-admin' ? !siteAdmin : !eventAdmin) return
    // En entrant depuis un challenge, proposer celui-ci s’il relève du gestionnaire.
    if (destination === 'event-admin' && page === 'challenge' && canManage)
      setEventAdminId(challengeId)
    setPage(destination)
    window.scrollTo(0, 0)
  }
  const challenge = visibleChallenges.find((c) => c.id === challengeId)
  // Invalider les réponses tardives après un changement de compte ou d’édition.
  const userScope = useRef('')
  const challengeRequest = useRef(0)
  userScope.current = session?.user.id ?? ''
  const loadHome = async () => {
    setHome(await fetchHome())
  }
  useEffect(() => {
    if (page === 'home') loadHome().catch(reportError)
  }, [page])
  const activeRule = rules.find((r) => r.id === ruleId)
  const [loadedContextKey, setLoadedContextKey] = useState('')
  const [loading, setLoading] = useState(false)
  const [refreshError, setRefreshError] = useState('')
  const [dataRevision, setDataRevision] = useState(0)
  // Les écritures d'activités confirmées ne rendent pas le contexte personnel caduc.
  const [activityRevision, setActivityRevision] = useState(0)
  const [bonusLoading, setBonusLoading] = useState(false)
  const loadedBonusHistory = useRef('')
  const [bonusError, setBonusError] = useState('')
  const [loadedPeerKey, setLoadedPeerKey] = useState('')
  const [dataError, setDataError] = useState('')
  const [loadedViewKey, setLoadedViewKey] = useState('')
  const scope = useRef('')
  const request = useRef(0)
  const rankRequest = useRef(0)
  const baseRead = useRef<AbortController | null>(null)
  const viewRead = useRef<AbortController | null>(null)
  const enrolled = challenge?.enrolled === true
  const flow = onboardingScreen({
    page,
    ready,
    recovery,
    feedback: authFeedback,
    callbackPending: initialAuthCallback.active && !authHandled.current,
    connected: !!session,
    event: !!pendingEvent,
    team: !!pendingTeam,
    bonus: !!pendingBonus
  })
  const participantPage =
    !flow &&
    page === 'challenge' &&
    !recovery &&
    !suspended &&
    enrolled &&
    challenge?.event_type !== 'program'
  const loadMode = tab === 'Activités' ? 'personal' : tab === 'Barèmes' ? 'rules' : 'basic'
  // Le contexte participant et celui de l’onglet ont des clés distinctes :
  // ne jamais afficher des informations chargées pour une autre édition ou vue.
  const key =
    (session?.user.id ?? '') +
    '|' +
    challengeId +
    '|' +
    loadMode +
    '|' +
    participantPage +
    '|' +
    dataRevision
  scope.current = key
  const viewScope = useRef('')
  const viewKey =
    (session?.user.id ?? '') +
    '|' +
    challengeId +
    '|' +
    (['Classements', 'Équipe'].includes(tab) ? selectedWeek : '') +
    '|' +
    tab +
    '|' +
    page +
    '|' +
    participantPage +
    '|' +
    dataRevision +
    '|' +
    (tab === 'Activités' ? '' : activityRevision)
  viewScope.current = viewKey
  const activeViewRequest = useRef<{ key: string; promise: Promise<void> } | null>(null)
  const finished =
    !!challenge &&
    (!!challenge.archived || challenge.status === 'closed' || challenge.ends_on < today())
  const canEnroll =
    !!challenge &&
    challenge.registration_open !== false &&
    challenge.access_mode !== 'private' &&
    challenge.status === 'published' &&
    !challenge.archived &&
    challenge.ends_on >= today()
  const canJoinTeam =
    !!challenge &&
    challenge.status === 'published' &&
    !challenge.archived &&
    challenge.ends_on >= today()
  const canEdit = !!challenge && challenge.status === 'published' && !challenge.archived
  const canAdd = canEdit && !!challenge && challenge.starts_on <= today()
  const dataReady = participantPage && loadedContextKey === key
  const viewReady = loadedViewKey === viewKey
  const peersReady = loadedPeerKey === viewKey
  const restrictedPreview = !enrolled
  useEffect(() => {
    if (!enrolled && tab !== 'Accueil') setTab('Accueil')
  }, [enrolled, tab])
  const goToBonuses = () => {
    bonusJump.current = true
    setTab('Barèmes')
  }
  useEffect(() => {
    if (tab !== 'Barèmes') {
      bonusJump.current = false
      return
    }
    if (bonusJump.current && dataReady) {
      const heading = document.getElementById('bonus-catalog-heading')
      if (heading) {
        bonusJump.current = false
        heading.focus({ preventScroll: true })
        heading.scrollIntoView({ block: 'start' })
      }
    }
  }, [tab, dataReady])
  // Les notifications de réussite sont propres à l’écran qui a lancé l’action.
  const noticeKey = (
    targetPage = page,
    targetTab = tab,
    targetCid = challengeId,
    targetProfile = profileId,
    targetTeam = teamProfileId
  ) =>
    JSON.stringify([
      session?.user.id ?? '',
      targetPage,
      targetTab,
      targetCid,
      targetTab === 'Profil' ? targetProfile || session?.user.id || '' : '',
      targetTab === 'Profil équipe' ? targetTeam : ''
    ])
  const noticeScope = noticeKey()
  const currentNoticeScope = useRef(noticeScope)
  currentNoticeScope.current = noticeScope
  const showMessage = (text: string) => setNotice(text ? { text } : null)
  const showSuccess = (text: string, target = noticeScope) => setNotice({ text, scope: target })
  useEffect(() => {
    if (!notice?.scope) return
    if (notice.scope !== noticeScope) {
      setNotice((current) => (current === notice ? null : current))
      return
    }
    const timer = window.setTimeout(
      () => setNotice((current) => (current === notice ? null : current)),
      5000
    )
    return () => window.clearTimeout(timer)
  }, [notice, noticeScope])
  const participantBusy = busy || !dataReady
  const reportError = (e: unknown) => {
    if (userScope.current === (session?.user.id ?? ''))
      showMessage(
        e instanceof Error
          ? e.message
          : typeof e === 'object' && e && 'message' in e
            ? String(e.message)
            : String(e)
      )
  }
  // Une seule mutation à la fois, même en cas de double clic.
  const runLock = useRef(false)
  const run = async (fn: () => Promise<void>) => {
    if (runLock.current) return
    runLock.current = true
    setBusy(true)
    showMessage('')
    try {
      await fn()
    } catch (e) {
      reportError(e)
    } finally {
      runLock.current = false
      setBusy(false)
    }
  }
  function unwrapResult<R extends { data: unknown; error: unknown }>(r: R): R['data'] {
    if (r.error) throw r.error
    return r.data
  }
  useEffect(() => {
    if (!db) return
    const {
      data: { subscription }
    } = db.auth.onAuthStateChange((event, s) => {
      setSession(s)
      setReady(true)
      if (event === 'PASSWORD_RECOVERY') {
        setRecovery(true)
        setPage('challenge')
      }
      if (event === 'SIGNED_OUT') {
        setAuthFeedback(null)
        setAuthDetail('')
        setEmailCode('')
        setPassword('')
        setAuthMode('login')
      }
    })
    return () => subscription.unsubscribe()
  }, [])
  useEffect(() => {
    if (!ready || authHandled.current || !initialAuthCallback.active) return
    authHandled.current = true
    const outcome = callbackOutcome(initialAuthCallback, session)
    if (outcome === 'recovery' || recovery) {
      setRecovery(true)
      setPage('challenge')
    } else if (outcome) {
      setAuthFeedback(outcome)
      setAuthMode('login')
      setPage(pendingEvent || pendingTeam || pendingBonus ? 'challenge' : 'home')
    }
    window.history.replaceState(window.history.state, '', clearAuthCallback(window.location.href))
    initialAuthCallback.token = null
  }, [ready, session, recovery])
  const authReturn = (kind: 'confirm' | 'recovery') =>
    authRedirect(
      pendingEvent
        ? eventLink(redirectTo, pendingEvent.event, pendingEvent.code)
        : pendingTeam
          ? teamInvitationLink(redirectTo, pendingTeam.edition, pendingTeam.code)
          : pendingBonus
            ? redirectTo + '?bonus=' + encodeURIComponent(pendingBonus)
            : redirectTo,
      kind
    )
  const continueAuth = () => {
    setAuthFeedback(null)
    setAuthDetail('')
    setAuthMode('login')
    if (!session || pendingEvent || pendingTeam || pendingBonus) setPage('challenge')
    else setPage('home')
  }
  async function verifyEmailCode(e: React.FormEvent) {
    e.preventDefault()
    if (!db || busy || !email.trim() || !/^\d{6,10}$/.test(emailCode)) return
    setBusy(true)
    setAuthDetail('')
    try {
      const result = unwrapResult(
        await db.auth.verifyOtp({ email: email.trim(), token: emailCode, type: 'signup' })
      )
      if (!result.session?.user.email_confirmed_at) throw Error('Confirmation non disponible')
      setEmailCode('')
      setPassword('')
      setAuthFeedback('confirmed')
      setPage(pendingEvent || pendingTeam || pendingBonus ? 'challenge' : 'home')
    } catch {
      setAuthDetail(
        'Code invalide ou expiré. Vérifie le dernier courriel reçu. Si le problème persiste, contacte le responsable du site.'
      )
    } finally {
      setBusy(false)
    }
  }
  // Récupérer les éditions et rôles en un seul appel ; ignorer les réponses obsolètes.
  async function loadChallenges(preferredEdition?: string) {
    if (!db || !session) return
    const uid = session.user.id,
      seq = ++challengeRequest.current
    setContextError('')
    const current = () => userScope.current === uid && challengeRequest.current === seq
    let access: {
      profile: { display_name: string; suspended: boolean }
      is_admin: boolean
      event_ids: string[]
      challenges: Challenge[]
    } | null
    try {
      access = unwrapResult(await readWithTimeout(db.rpc('my_app_context'))) as {
        profile: { display_name: string; suspended: boolean }
        is_admin: boolean
        event_ids: string[]
        challenges: Challenge[]
      } | null
    } catch (e) {
      if (current())
        setContextError(
          e instanceof Error
            ? e.message
            : typeof e === 'object' && e && 'message' in e
              ? String(e.message)
              : String(e)
        )
      throw e
    }
    if (!current()) return
    if (!access) {
      setAdminUser('')
      setModeration({ uid: '', ids: [] })
      setChallenges([])
      setChallengeId('')
      setContextError('Profil utilisateur introuvable. Contacte le responsable du site.')
      throw Error('Profil utilisateur introuvable. Contacte le responsable du site.')
    }
    const admin = access.is_admin === true,
      ids = access.event_ids ?? [],
      data = access.challenges ?? []
    setProfileName(access.profile.display_name)
    setSuspended(Boolean(access.profile.suspended))
    setAdminUser(admin ? uid : '')
    setModeration((old) =>
      old.uid === uid && old.ids.join('|') === ids.join('|') ? old : { uid, ids }
    )
    setChallenges((old) => (JSON.stringify(old) === JSON.stringify(data) ? old : data))
    setContextOwner(uid)
    if (preferredEdition && !data.some((c) => c.id === preferredEdition))
      throw Error('Tu n’as plus accès à cet événement. Actualise la liste de tes inscriptions.')
    setChallengeId(
      (old) =>
        preferredEdition ??
        (data.some((c) => c.id === old)
          ? old
          : (data.find((c) => c.enrolled)?.id ?? data[0]?.id ?? ''))
    )
    return data
  }
  const homeRefresh = useRef(false)
  useEffect(() => {
    if (page !== 'home') {
      homeRefresh.current = true
      return
    }
    if (session && homeRefresh.current && contextOwner === session.user.id) {
      homeRefresh.current = false
      void loadChallenges().catch(reportError)
    }
  }, [page, session?.user.id, contextOwner])
  const managementRefresh = useRef(loadChallenges)
  managementRefresh.current = loadChallenges
  useEffect(() => {
    if (flow || !session || contextOwner !== session.user.id || !managementPage) return
    return startVisibleRefresh({
      document,
      window,
      interval: screenRefreshInterval('Administration'),
      refresh: () => managementRefresh.current().catch(reportError)
    })
  }, [session?.user.id, managementPage, contextOwner, flow])
  // Only the active screen requests its supplementary data.
  // Rafraîchir la vue courante sans écraser un résultat plus récent.
  async function refreshRankings(id: string, force = false): Promise<void> {
    if (!db || !session || !id || !participantPage || viewScope.current !== viewKey) return
    if (
      restrictedPreview ||
      !['Accueil', 'Classements', 'Équipe', 'Activités', 'Barèmes'].includes(tab)
    )
      return
    if (!force && activeViewRequest.current?.key === viewKey)
      return activeViewRequest.current.promise

    viewRead.current?.abort()
    const controller = new AbortController()
    viewRead.current = controller
    const read = <T,>(query: { abortSignal(signal: AbortSignal): PromiseLike<T> }) =>
      readWithTimeout(query, 20000, controller.signal)
    const seq = ++rankRequest.current
    const current = () =>
      !controller.signal.aborted && viewScope.current === viewKey && rankRequest.current === seq
    const task = (async () => {
      try {
        if (tab === 'Accueil') {
          const data = unwrapResult(
            await read(
              db!.rpc('my_dashboard_summary', { p_challenge: id, p_week: weekStart(today()) })
            )
          ) as DashboardSummary | null
          if (current()) setDashboard(data)
        } else if (tab === 'Classements') {
          const data = unwrapResult(
            await read(db!.rpc('ranking_bundle', { p_challenge: id, p_week: selectedWeek }))
          ) as RankingBundle | null
          if (!data) throw Error('Classements non accessibles.')
          if (current()) {
            setIndividual(data.individual)
            setTeams(data.teams)
          }
        } else if (tab === 'Équipe') {
          const details = unwrapResult(
            await read(db!.rpc('my_team_details', { p_challenge: id, p_week: selectedWeek }))
          ) as TeamDetails | null
          if (current()) {
            setTeamDetails(details)
            if (details)
              setTeam((old) =>
                old?.id === details.team_id
                  ? {
                      ...old,
                      members: details.members.length,
                      emblem: details.emblem ?? old.emblem,
                      motto: details.motto ?? old.motto
                    }
                  : old
              )
          }
        } else if (tab === 'Activités') {
          // La sélection des coéquipiers ne doit pas attendre le calcul des récompenses.
          const results = await Promise.allSettled([
            read(db!.rpc('my_activity_bonus_awards', { p_challenge: id })).then((awards) => {
              if (current()) setActivityAwards(unwrapResult(awards) as ActivityBonusAward[])
            }),
            read(db!.rpc('my_team_peers', { p_challenge: id })).then((peers) => {
              if (current()) {
                setTeamPeers(unwrapResult(peers) as Peer[])
                setLoadedPeerKey(viewKey)
              }
            })
          ])
          const failed = results.find((result) => result.status === 'rejected')
          if (failed?.status === 'rejected') throw failed.reason
        } else if (tab === 'Barèmes') {
          const [offers, collective] = await Promise.all([
            read(db!.rpc('qr_bonus_catalog', { p_challenge: id })),
            read(db!.rpc('collective_bonus_catalog', { p_challenge: id }))
          ])
          if (current()) {
            setQrOffers(unwrapResult(offers) as QRBonusOffer[])
            setCollectiveOffers(unwrapResult(collective) as CollectiveOffer[])
          }
        }
        if (current()) {
          setRefreshError('')
          setLoadedViewKey(viewKey)
        }
      } catch (e) {
        if (!current()) return
        setRefreshError(
          e instanceof Error
            ? e.message
            : typeof e === 'object' && e && 'message' in e
              ? String(e.message)
              : String(e)
        )
        throw e
      } finally {
        controller.abort()
        if (viewRead.current === controller) {
          viewRead.current = null
          activeViewRequest.current = null
        }
      }
    })()
    activeViewRequest.current = { key: viewKey, promise: task }
    return task
  }

  // Membership/team are common; personal history is not needed for rankings,
  // team or profile. Changing the selected week never reloads all activities.
  // Charger les informations nécessaires à l’onglet, sans requêtes inutiles.
  async function refresh(id: string, refreshView = true, bonusesOnly = false) {
    if (!db || !session || !id || !participantPage || scope.current !== key) return
    baseRead.current?.abort()
    const controller = new AbortController()
    baseRead.current = controller
    const read = <T,>(query: { abortSignal(signal: AbortSignal): PromiseLike<T> }) =>
      readWithTimeout(query, 20000, controller.signal)
    const seq = ++request.current
    const current = () =>
      !controller.signal.aborted && scope.current === key && request.current === seq
    if (!bonusesOnly) {
      loadedBonusHistory.current = ''
      setLoading(true)
      setDataError('')
    }
    const personal = loadMode === 'personal'
    setBonusLoading(loadMode !== 'basic')
    setBonusError('')
    try {
      let member = membership
      if (!bonusesOnly) {
        // Les lectures indépendantes partent ensemble. L'accès reste contrôlé par RLS.
        const [context, rr, aa] = await Promise.all([
          read(db.rpc('my_edition_context', { p_challenge: id })),
          loadMode !== 'basic'
            ? read(db.from('rules').select('*').eq('challenge_id', id).order('sort_order'))
            : Promise.resolve({ data: [], error: null }),
          personal
            ? fetchAllRows(
                (from, to) =>
                  read(
                    db!
                      .from('activities')
                      .select('id,rule_id,activity_date,quantity,group_member_ids')
                      .eq('challenge_id', id)
                      .eq('user_id', session.user.id)
                      .order('activity_date', { ascending: false })
                      .order('id')
                      .range(from, to)
                  ),
                250,
                current
              )
            : Promise.resolve({ data: [], error: null })
        ])
        if (!current()) return
        const data = unwrapResult(context) as { member: Member; team: Team | null } | null
        member = data?.member ?? null
        const sports = orderSports(unwrapResult(rr) as Rule[])
        const history = unwrapResult(aa) as Activity[]
        setMembership(member)
        setTeam(data?.team ?? null)
        setRules(sports)
        setRuleId((old) => (sports.some((rule) => rule.id === old) ? old : (sports[0]?.id ?? '')))
        setActivities(history)
        setBonusActivities([])
        setAutomaticRules([])
        setLoadedContextKey(key)
        setLoading(false)
      }
      // Les données secondaires peuvent être lentes ou indisponibles sans empêcher une déclaration.
      if ((personal && member) || loadMode === 'rules') {
        const results = await Promise.allSettled([
          read(
            db.rpc('automatic_bonus_rules', {
              p_challenge: id,
              p_include_earned: personal
            })
          ).then((result) => {
            if (current()) setAutomaticRules(unwrapResult(result) as AutomaticBonusRule[])
          }),
          personal && loadedBonusHistory.current !== key
            ? fetchAllRows(
                (from, to) =>
                  read(
                    db!
                      .rpc('my_bonus_activities', { p_challenge: id })
                      .order('activity_date', { ascending: false })
                      .order('id')
                      .range(from, to)
                  ),
                250,
                current
              ).then((result) => {
                if (current()) {
                  setBonusActivities(unwrapResult(result) as BonusActivity[])
                  loadedBonusHistory.current = key
                }
              })
            : Promise.resolve()
        ])
        if (!current()) return
        if (results.some((result) => result.status === 'rejected'))
          setBonusError('Les bonus n’ont pas tous pu être actualisés.')
      }
      if (refreshView && current()) await refreshRankings(id, true)
    } catch (e) {
      if (!current()) return
      setDataError(
        e instanceof Error
          ? e.message
          : typeof e === 'object' && e && 'message' in e
            ? String(e.message)
            : String(e)
      )
      throw e
    } finally {
      if (current()) {
        setLoading(false)
        setBonusLoading(false)
      }
      controller.abort()
      if (baseRead.current === controller) baseRead.current = null
    }
  }
  useEffect(() => {
    ++request.current
    ++rankRequest.current
    setContextOwner('')
    setContextError('')
    setChallenges([])
    setChallengeId('')
    setEventAdminId('')
    setActivities([])
    setBonusActivities([])
    setAutomaticRules([])
    setActivityAwards([])
    setQrOffers([])
    setCollectiveOffers([])
    setMembership(null)
    setTeam(null)
    setTeamDetails(null)
    setDashboard(null)
    setTeamPeers([])
    setLoadedPeerKey('')
    activeViewRequest.current = null
    setIndividual([])
    setTeams([])
    setRules([])
    setAdminUser('')
    setModeration({ uid: '', ids: [] })
    ++challengeRequest.current
    setSuspended(false)
    setTab('Accueil')
    setProfileId('')
    setTeamProfileId('')
    setGroupIds([])
    setProfileName('')
    setLoadedContextKey('')
    setRefreshError('')
    setLoading(false)
    if (session) loadChallenges().catch(reportError)
  }, [session?.user.id])
  // Reset sensitive state only when the account or edition changes.
  useEffect(() => {
    ++request.current
    ++rankRequest.current
    activeViewRequest.current = null
    bonusJump.current = false
    setEditingActivityId('')
    setActivityQuantity('')
    setGroupIds([])
    setProfileId('')
    setTeamProfileId('')
    setHistoryRule('')
    setHistoryWeek(false)
    setLoadedContextKey('')
    setActivities([])
    setBonusActivities([])
    setAutomaticRules([])
    setActivityAwards([])
    setQrOffers([])
    setCollectiveOffers([])
    setRules([])
    setMembership(null)
    setTeam(null)
    setTeamDetails(null)
    setDashboard(null)
    setTeamPeers([])
    setLoadedPeerKey('')
    setIndividual([])
    setTeams([])
    setRefreshError('')
    setDataError('')
    setLoadedViewKey('')
    setLoading(false)
  }, [challengeId, session?.user.id])

  useEffect(() => {
    if (!participantPage || !session || !challengeId) {
      setLoading(false)
      return
    }
    // Une écriture locale confirmée est déjà dans l'historique : seuls les bonus
    // dépendant du serveur sont à relire. Un changement de contexte recharge tout.
    void refresh(challengeId, false, dataReady && loadMode === 'personal').catch(() => {})
    return () => {
      baseRead.current?.abort()
      baseRead.current = null
    }
  }, [key, participantPage, activityRevision])

  useEffect(() => {
    ++rankRequest.current
    activeViewRequest.current = null
    setRefreshError('')
    setLoadedViewKey('')
    if (!participantPage || !session || !challengeId) return
    if (tab === 'Accueil') setDashboard(null)
    if (tab === 'Classements') {
      setIndividual([])
      setTeams([])
    }
    if (tab === 'Équipe') {
      setTeamDetails(null)
    }
    if (tab === 'Activités') {
      setActivityAwards([])
      if (!peersReady) setTeamPeers([])
    }
    if (tab === 'Barèmes') {
      setQrOffers([])
      setCollectiveOffers([])
    }
    if (['Accueil', 'Classements', 'Équipe'].includes(tab)) {
      const stop = startVisibleRefresh({
        document,
        window,
        interval: screenRefreshInterval(tab, finished),
        focusInterval: finished ? screenRefreshInterval(tab, true) : 15000,
        refresh: () => refreshRankings(challengeId)
      })
      return () => {
        stop()
        viewRead.current?.abort()
        viewRead.current = null
        activeViewRequest.current = null
      }
    }
    if (tab === 'Activités' || tab === 'Barèmes') void refreshRankings(challengeId).catch(() => {})
    return () => {
      viewRead.current?.abort()
      viewRead.current = null
      activeViewRequest.current = null
    }
  }, [viewKey, participantPage, finished, activityRevision])
  // Parcours Auth : connexion, création du compte et récupération de mot de passe.
  async function auth(e: React.FormEvent) {
    e.preventDefault()
    if (!db) return
    await run(async () => {
      if (recovery) {
        unwrapResult(await db!.auth.updateUser({ password }))
        setRecovery(false)
        setPassword('')
        setAuthFeedback(null)
        showMessage('Mot de passe modifié.')
        return
      }
      if (authMode === 'reset') {
        unwrapResult(
          await db!.auth.resetPasswordForEmail(email.trim(), { redirectTo: authReturn('recovery') })
        )
        showMessage('Si le compte existe, un courriel de réinitialisation a été envoyé.')
        return
      }
      if (authMode === 'signup') {
        const r = unwrapResult(
          await db!.auth.signUp({
            email: email.trim(),
            password,
            options: { data: { display_name: signupName }, emailRedirectTo: authReturn('confirm') }
          })
        )
        setPassword('')
        setAuthDetail('')
        setAuthFeedback(r.session ? 'confirmed' : 'waiting')
        if (r.session) setPage(pendingEvent || pendingTeam || pendingBonus ? 'challenge' : 'home')
        return
      }
      try {
        unwrapResult(await db!.auth.signInWithPassword({ email: email.trim(), password }))
        setAuthFeedback(null)
        setAuthDetail('')
        setPassword('')
        setPage(pendingEvent || pendingTeam || pendingBonus ? 'challenge' : 'home')
      } catch (e) {
        if (typeof e === 'object' && e && 'code' in e && e.code === 'email_not_confirmed') {
          setPassword('')
          setAuthFeedback('waiting')
          setAuthDetail('Ton adresse courriel doit être confirmée avant de te connecter.')
          return
        }
        throw e
      }
    })
  }

  const bonusPoints = Number(challenge?.group_bonus_points ?? 0),
    bonusMin = Number(challenge?.group_bonus_min_members ?? 3),
    bonusLimit = Number(challenge?.group_bonus_weekly_limit ?? 1)
  const peers = peersReady ? teamPeers : []
  const bonusTotal = useMemo(
    () => bonusActivities.reduce((s, b) => s + Number(b.points), 0),
    [bonusActivities]
  )
  const weeklyQr = useMemo(
    () => bonusActivities.filter((b) => weekStart(b.activity_date) === selectedWeek),
    [bonusActivities, selectedWeek]
  )
  const bonusWeekly = useMemo(() => weeklyQr.reduce((s, b) => s + Number(b.points), 0), [weeklyQr])
  // Invitations : un participant déjà inscrit rejoint directement son édition.
  const dismissEvent = () => {
    setPendingEvent(null)
    window.history.replaceState(window.history.state, '', clearEventLink(window.location.href))
  }
  const knownEventId = enrolledEventId(
    pendingEvent,
    visibleChallenges,
    contextOwner,
    session?.user.id,
    suspended
  )
  useEffect(() => {
    if (flow !== 'event' || !knownEventId || contextError) return
    dismissEvent()
    setChallengeId(knownEventId)
    setTab('Accueil')
    setPage('challenge')
    setAuthFeedback(null)
  }, [flow, knownEventId, contextError])
  const existingEvent = async (id: string, signal: AbortSignal) => {
    const uid = session?.user.id
    if (!uid || signal.aborted || userScope.current !== uid) return
    const target = { event: id, code: null }
    let confirmed = enrolledEventId(target, visibleChallenges, contextOwner, uid, suspended)
    if (!confirmed) {
      const data = await loadChallenges()
      if (signal.aborted || userScope.current !== uid) return
      confirmed = enrolledEventId(target, data ?? [], uid, uid, suspended)
    }
    if (!confirmed) throw Error('Impossible de confirmer ton inscription. Réessaie.')
    if (signal.aborted || userScope.current !== uid) return
    dismissEvent()
    setChallengeId(confirmed)
    setTab('Accueil')
    setPage('challenge')
    setAuthFeedback(null)
  }
  const openEvent = (id: string) => {
    if (!session) {
      setPage('challenge')
      return
    }
    if (!visibleChallenges.some((c) => c.id === id)) {
      void run(async () => {
        await loadChallenges(id)
        if (userScope.current === session.user.id) {
          setTab('Accueil')
          setPage('challenge')
          setAuthFeedback(null)
        }
      })
      return
    }
    setChallengeId(id)
    setTab('Accueil')
    setPage('challenge')
    setAuthFeedback(null)
  }
  const inviteEvent = (invitation: EventInvitation) => {
    setPendingTeam(null)
    setPendingBonus('')
    setPendingEvent(invitation)
    window.history.replaceState(
      window.history.state,
      '',
      eventLink(window.location.href, invitation.event, invitation.code)
    )
    setPage('challenge')
  }
  const joinedEvent = async (id: string) => {
    const uid = session?.user.id
    if (userScope.current !== uid) return
    await loadChallenges(id)
    if (userScope.current !== uid) return
    dismissEvent()
    setTab('Accueil')
    setPage('challenge')
    setDataRevision((v) => v + 1)
    showSuccess('Inscription effectuée.', noticeKey('challenge', 'Accueil', id))
  }
  const dismissTeam = () => {
    setPendingTeam(null)
    window.history.replaceState(window.history.state, '', clearTeamInvitation(window.location.href))
  }
  const joinedTeam = async (id: string) => {
    const uid = session?.user.id
    if (userScope.current !== uid) return
    await loadChallenges(id)
    if (userScope.current !== uid) return
    dismissTeam()
    setPage('challenge')
    setTab('Équipe')
    showSuccess('Équipe rejointe.', noticeKey('challenge', 'Équipe', id))
    setDataRevision((v) => v + 1)
  }
  const dismissBonus = () => {
    setPendingBonus('')
    window.history.replaceState(window.history.state, '', clearBonusLink(window.location.href))
  }
  const claimedBonus = (result: ClaimedBonus) => {
    if (userScope.current !== session?.user.id) return
    dismissBonus()
    setPage('challenge')
    setTab('Profil')
    setProfileId(session?.user.id ?? '')
    showSuccess(
      'Bonus ajouté : ' + result.title + ' (+' + fmt(Number(result.points)) + ' pts)',
      noticeKey('challenge', 'Profil', result.challenge_id, session?.user.id ?? '')
    )
    if (challengeId !== result.challenge_id) setChallengeId(result.challenge_id)
    setDataRevision((v) => v + 1)
  }
  // Lors de la modification d’une activité, conserver les coéquipiers historiques.
  const originalGroupIds =
    activities.find((a) => a.id === editingActivityId)?.group_member_ids ?? []
  const historicalPeers = groupIds.filter(
    (id) => originalGroupIds.includes(id) && !peers.some((p) => p.id === id)
  )
  const groupValid =
    groupIds.length <= 50 &&
    groupIds.every(
      (id) => originalGroupIds.includes(id) || (peersReady && peers.some((p) => p.id === id))
    )
  const openProfile = (id: string) => {
    setProfileId(id)
    setTab('Profil')
  }
  const openTeamProfile = (id: string) => {
    setTeamProfileId(id)
    setTab('Profil équipe')
  }
  const clearGroup = () => {
    setGroupIds([])
  }
  const weekActivities = useMemo(
    () => activities.filter((a) => weekStart(a.activity_date) === selectedWeek),
    [activities, selectedWeek]
  )
  const visibleActivities = useMemo(
    () =>
      (historyWeek ? weekActivities : activities).filter(
        (a) => !historyRule || a.rule_id === historyRule
      ),
    [activities, weekActivities, historyWeek, historyRule]
  )
  const validQuantity =
    Number.isFinite(Number(activityQuantity)) &&
    Number(activityQuantity) > 0 &&
    Number(activityQuantity) <= 1000000
  const validActivityDate =
    !!challenge &&
    /^\d{4}-\d{2}-\d{2}$/.test(activityDate) &&
    activityDate >= challenge.starts_on &&
    activityDate <= challenge.ends_on &&
    activityDate <= today()
  const declarationTargets = useDeclarationTargets({
    userId: session?.user.id ?? '',
    eventId: challengeId,
    targetId: ruleId,
    kind: 'challenge',
    date: activityDate,
    enabled:
      participantPage &&
      tab === 'Activités' &&
      dataReady &&
      canAdd &&
      !editingActivityId &&
      validActivityDate &&
      !!activeRule &&
      otherActiveEvents(visibleChallenges, challengeId, activityDate, calendarDate)
  })
  const candidate = {
    id: editingActivityId || 'preview',
    rule_id: ruleId,
    activity_date: activityDate,
    quantity: Number(activityQuantity),
    group_member_ids: groupIds
  }
  const automaticRows = useMemo(
    () => automaticBonusRows(activities, automaticRules, rules),
    [activities, automaticRules, rules]
  )
  const automaticTotal = useMemo(
    () => automaticRows.reduce((s, b) => s + b.points, 0),
    [automaticRows]
  )
  const automaticWeekly = useMemo(
    () =>
      automaticRows
        .filter((b) => weekStart(b.activity_date) === selectedWeek)
        .reduce((s, b) => s + b.points, 0),
    [automaticRows, selectedWeek]
  )
  const groupRows = useMemo(
    () => groupBonusRows(activities, bonusPoints, bonusMin, bonusLimit),
    [activities, bonusPoints, bonusMin, bonusLimit]
  )
  const groupTotal = useMemo(() => groupRows.reduce((sum, b) => sum + b.points, 0), [groupRows])
  const groupWeekly = useMemo(
    () => groupBonus(weekActivities, bonusPoints, bonusMin, bonusLimit),
    [weekActivities, bonusPoints, bonusMin, bonusLimit]
  )
  const sportScores = useMemo(() => scoreBreakdown(activities, rules), [activities, rules])
  const activityTotal =
    useMemo(() => sportScores.reduce((s, b) => s + b.points, 0), [sportScores]) + groupTotal
  const weeklyDetails = useMemo(
    () => new Map(sportScores.filter((b) => b.week === selectedWeek).map((b) => [b.rule_id, b])),
    [sportScores, selectedWeek]
  )
  const activityWeekly =
    useMemo(
      () => Array.from(weeklyDetails.values()).reduce((s, b) => s + b.points, 0),
      [weeklyDetails]
    ) + groupWeekly
  // Estimation de l’impact avant enregistrement ; le calcul officiel est effectué par SQL.
  const preview = useMemo(() => {
    if (
      tab !== 'Activités' ||
      !dataReady ||
      !activeRule ||
      !validActivityDate ||
      !validQuantity ||
      !groupValid
    )
      return null
    const after = [...activities.filter((a) => a.id !== candidate.id), candidate]
    const nextGroupTotal = groupBonus(after, bonusPoints, bonusMin, bonusLimit)
    return {
      groupDelta: nextGroupTotal - groupTotal,
      delta:
        scoreBreakdown(after, rules).reduce((s, b) => s + b.points, 0) +
        nextGroupTotal -
        activityTotal +
        automaticBonusRows(after, automaticRules, rules).reduce((s, b) => s + b.points, 0) -
        automaticTotal
    }
  }, [
    tab,
    dataReady,
    activeRule,
    activityDate,
    validActivityDate,
    validQuantity,
    groupValid,
    activities,
    editingActivityId,
    ruleId,
    activityQuantity,
    groupIds,
    rules,
    bonusPoints,
    bonusMin,
    bonusLimit,
    groupTotal,
    activityTotal,
    automaticRules,
    automaticTotal
  ])
  const weeklyRows = useMemo(
    () =>
      rules
        .map((r) => ({
          rule: r,
          quantity: weeklyDetails.get(r.id)?.quantity ?? 0,
          points: weeklyDetails.get(r.id)?.points ?? 0
        }))
        .filter((row) => row.quantity > 0),
    [rules, weeklyDetails]
  )
  const sortedBonusHistory = useMemo(
    () =>
      [...bonusActivities, ...automaticRows, ...groupRows].sort(
        (a, b) => b.activity_date.localeCompare(a.activity_date) || a.id.localeCompare(b.id)
      ),
    [bonusActivities, automaticRows, groupRows]
  )

  // Invalidate the current screen after a successful write, even if the user navigated during the request.
  const mutate = (fn: () => Promise<unknown>, message: string) =>
    run(async () => {
      const uid = session?.user.id
      await fn()
      if (userScope.current === uid) {
        if (message === 'Inscription effectuée.') await loadChallenges()
        if (userScope.current !== uid) return
        if (currentNoticeScope.current === noticeScope) showSuccess(message)
        setDataRevision((v) => v + 1)
      }
    })
  // Intégrer uniquement la ligne réellement confirmée par le serveur.
  // Une lecture ancienne ne peut pas écraser ce résultat ni bloquer la prochaine saisie.
  const activityCommitted = (id: string, row: Activity | null, message: string) => {
    if (userScope.current !== session?.user.id) return
    if (scope.current === key) {
      baseRead.current?.abort()
      ++request.current
      setActivities((old) => applyActivityChange(old, id, row))
      setBonusLoading(true)
      if (!row && id === editingActivityId) {
        setEditingActivityId('')
        setActivityQuantity('')
        clearGroup()
      }
    } else {
      setDataRevision((v) => v + 1)
    }
    if (currentNoticeScope.current === noticeScope) showSuccess(message)
    setActivityRevision((v) => v + 1)
  }

  async function save(e: React.FormEvent) {
    e.preventDefault()
    if (
      !db ||
      !session ||
      participantBusy ||
      !dataReady ||
      !membership ||
      !(editingActivityId ? canEdit : canAdd) ||
      !validQuantity ||
      !validActivityDate ||
      !groupValid ||
      !activeRule ||
      (!editingActivityId && declarationTargets.loading)
    )
      return
    await run(async () => {
      const data = {
        challenge_id: challengeId,
        user_id: session.user.id,
        rule_id: ruleId,
        activity_date: activityDate,
        quantity: Number(activityQuantity),
        group_member_ids: groupIds
      }
      const fields = 'id,rule_id,activity_date,quantity,group_member_ids'
      let row: Activity,
        count = 1
      if (editingActivityId) {
        row = unwrapResult(
          await db!
            .from('activities')
            .update(data)
            .eq('id', editingActivityId)
            .eq('challenge_id', challengeId)
            .eq('user_id', session.user.id)
            .select(fields)
            .single()
        ) as Activity
      } else {
        const result = await declarationTargets.declare(Number(activityQuantity), groupIds)
        if (!result.activity) throw Error('Activité indisponible.')
        row = result.activity
        count = result.count
      }
      activityCommitted(
        row.id,
        row,
        count > 1 ? 'Activité enregistrée dans ' + count + ' événements.' : 'Activité enregistrée.'
      )
      if (scope.current === key) {
        setEditingActivityId('')
        setActivityQuantity('')
        clearGroup()
      }
    })
  }
  async function deleteActivity(id: string) {
    if (!db || !session || participantBusy || !canEdit) return
    await run(async () => {
      unwrapResult(
        await db!
          .from('activities')
          .delete()
          .eq('id', id)
          .eq('challenge_id', challengeId)
          .eq('user_id', session.user.id)
          .select('id')
          .single()
      )
      activityCommitted(id, null, 'Activité supprimée.')
    })
  }
  useEffect(() => {
    setHistoryLimit(10)
    setBonusHistoryLimit(10)
  }, [challengeId, session?.user.id, tab])
  useEffect(() => {
    setHistoryLimit(10)
  }, [historyRule, historyWeek, selectedWeek])
  const [rankMode, setRankMode] = useState('total')
  const [rankView, setRankView] = useState<'top' | 'near' | 'all'>('top')
  // Petits rendus réutilisables avant la composition des écrans.
  const ranking = (list: Rank[], personal = false) => (
    <Ranking
      competition={challenge?.visual_style === 'chrono'}
      rows={list}
      mode={rankMode}
      display={rankView}
      ownId={personal ? session?.user.id : team?.id}
      teamRanking={!personal}
      onProfile={membership || isAdmin ? (personal ? openProfile : openTeamProfile) : undefined}
      onShowOwn={() => setRankView('near')}
    />
  )
  return (
    <div
      className={
        (page === 'challenge' && session && !flow && !recovery && challenge) || seasonalPalette
          ? 'event-app event-theme-scope'
          : 'event-app'
      }
      data-event-theme={
        page === 'challenge' && session && !flow && !recovery && challenge
          ? effectiveEventTheme(challenge.visual_theme, calendarDate)
          : seasonalPalette
      }
      data-event-style={
        page === 'challenge' && session && !flow && !recovery && challenge
          ? (challenge.visual_style ?? 'standard')
          : undefined
      }
    >
      <header>
        <div className="header-inner">
          <div className="header-left">
            <button
              type="button"
              className="brand-button"
              aria-label="Accueil général ZeChallenge sportif"
              onClick={() => {
                if (flow === 'checking') return
                if (flow === 'feedback') {
                  continueAuth()
                  return
                }
                if (flow) {
                  dismissEvent()
                  dismissTeam()
                  dismissBonus()
                }
                setAuthFeedback(null)
                setPage('home')
              }}
            >
              <Brand />
            </button>
            {session &&
              !recovery &&
              !flow &&
              page !== 'home' &&
              page !== 'sport-overview' &&
              !managementPage && (
                <label className="edition-picker header-edition">
                  <span>Édition</span>
                  <select
                    aria-label="Édition"
                    value={challengeId}
                    onChange={(e) => {
                      setChallengeId(e.target.value)
                      setTab('Accueil')
                      setPage('challenge')
                    }}
                  >
                    <option value="" disabled>
                      Sélectionner
                    </option>
                    {groupEventKinds(visibleChallenges).map((group) => (
                      <optgroup key={group.type} label={group.label}>
                        {group.events.map((c) => (
                          <option key={c.id} value={c.id}>
                            {editionOptionLabel(c, isAdmin || managedIds.includes(c.id))}
                          </option>
                        ))}
                      </optgroup>
                    ))}
                  </select>
                </label>
              )}
          </div>
          <div className="header-actions">
            <button
              type="button"
              className="icon-button outline"
              aria-label={theme === 'dark' ? 'Activer le mode clair' : 'Activer le mode sombre'}
              title={theme === 'dark' ? 'Mode clair' : 'Mode sombre'}
              onClick={toggle}
            >
              <Glyph name={theme === 'dark' ? 'sun' : 'moon'} />
            </button>
            {session && !flow && !recovery && !suspended && (
              <button
                type="button"
                className={
                  page === 'sport-overview'
                    ? 'personal-overview-link'
                    : 'outline personal-overview-link'
                }
                aria-current={page === 'sport-overview' ? 'page' : undefined}
                onClick={() => {
                  setPage('sport-overview')
                  window.scrollTo(0, 0)
                }}
              >
                Mon bilan
              </button>
            )}
            {session && !flow && (
              <button type="button" className="outline" onClick={() => setPage('account')}>
                Mon compte
              </button>
            )}
            {session ? (
              <button
                className="outline logout"
                aria-label="Déconnexion"
                onClick={() =>
                  run(async () => {
                    const { error } = await db!.auth.signOut()
                    if (error) throw error
                    setPage('home')
                  })
                }
              >
                <Glyph name="logout" size={18} />
                <span>Déconnexion</span>
              </button>
            ) : db && !recovery ? (
              <button
                className="outline login"
                onClick={() => {
                  setAuthMode('login')
                  setAuthFeedback(null)
                  setAuthDetail('')
                  setPage('challenge')
                }}
              >
                Connexion
              </button>
            ) : null}
          </div>
        </div>
      </header>
      <main>
        {ready &&
          !flow &&
          !recovery &&
          (page === 'home' || page === 'challenge' || managementPage) &&
          (siteAdmin || eventAdmin) && (
            <nav className="management-nav" aria-label="Espaces d’administration">
              {managementPage && (
                <button type="button" className="outline" onClick={() => setPage('home')}>
                  <Glyph name="home" size={16} /> Accueil du site
                </button>
              )}
              {siteAdmin && (
                <button
                  type="button"
                  className={page === 'site-admin' ? 'selected' : 'outline'}
                  aria-current={page === 'site-admin' ? 'page' : undefined}
                  onClick={() => openManagement('site-admin')}
                >
                  <Glyph name="settings" size={16} /> Administration du site
                </button>
              )}
              {eventAdmin && (
                <button
                  type="button"
                  className={page === 'event-admin' ? 'selected' : 'outline'}
                  aria-current={page === 'event-admin' ? 'page' : undefined}
                  onClick={() => openManagement('event-admin')}
                >
                  <Glyph name="trophy" size={16} /> Gestion des événements
                </button>
              )}
            </nav>
          )}
        {page === 'challenge' && session && !flow && !recovery && challenge && (
          <EventStyleHeader event={challenge} today={today()} />
        )}
        {flow === 'checking' && (
          <section className="auth-feedback" role="status">
            Vérification du courriel…
          </section>
        )}
        {flow === 'feedback' && (
          <section
            className={
              'auth-feedback ' + (authFeedback === 'confirmed' ? 'auth-feedback-success' : '')
            }
            role={authFeedback === 'invalid' ? 'alert' : 'status'}
          >
            <div className="auth-feedback-icon">
              <Glyph name={authFeedback === 'confirmed' ? 'check' : 'activity'} size={30} />
            </div>
            <div>
              <h2>
                {authFeedback === 'confirmed'
                  ? 'Courriel confirmé!'
                  : authFeedback === 'invalid'
                    ? 'Lien de confirmation invalide ou expiré'
                    : 'Vérification du courriel'}
              </h2>
              <p>
                {authFeedback === 'confirmed'
                  ? 'Ton compte est prêt. Bienvenue sur ZeChallenge sportif!'
                  : authFeedback === 'invalid'
                    ? 'Ce lien ne peut plus être utilisé. Si ton compte est déjà confirmé, connecte-toi. Sinon, contacte le responsable du site.'
                    : 'Connecte-toi pour vérifier que ton compte est actif. Si tu ne parviens pas à confirmer ton compte, contacte le responsable du site.'}
              </p>
              <div className="admin-actions">
                <button type="button" onClick={continueAuth}>
                  {session ? 'Continuer' : 'Se connecter'}
                </button>
              </div>
            </div>
          </section>
        )}
        {!flow &&
          notice &&
          (!notice.scope || notice.scope === noticeScope) &&
          !(
            participantPage &&
            tab === 'Activités' &&
            dataReady &&
            membership &&
            canAdd &&
            notice.scope === noticeScope &&
            notice.text.startsWith('Activité enregistrée')
          ) && (
            <p className="notice" role="status">
              {notice.text}
            </p>
          )}
        {ready &&
          pendingEvent &&
          !recovery &&
          page === 'challenge' &&
          (flow === 'event' || (!session && !flow)) &&
          (session ? (
            contextError || contextOwner !== session.user.id || knownEventId ? (
              <section className="team-invitation-notice">
                {contextError ? (
                  <p role="alert">
                    {contextError}{' '}
                    <button
                      className="link"
                      onClick={() => void loadChallenges().catch(reportError)}
                    >
                      Réessayer
                    </button>
                  </p>
                ) : (
                  <p role="status">Accès à l’événement…</p>
                )}
                <button
                  className="link"
                  onClick={() => {
                    dismissEvent()
                    setPage('home')
                  }}
                >
                  Fermer
                </button>
              </section>
            ) : (
              <EventInviteClaim
                calendarDate={calendarDate}
                key={session.user.id + '|' + pendingEvent.event + '|' + pendingEvent.code}
                invitation={pendingEvent}
                onDismiss={() => {
                  dismissEvent()
                  setPage('home')
                }}
                onJoined={joinedEvent}
                onExisting={existingEvent}
              />
            )
          ) : (
            <p className="notice">
              Connecte-toi ou crée un compte pour rejoindre l’événement.{' '}
              <button
                className="link"
                onClick={() => {
                  dismissEvent()
                  setPage('home')
                }}
              >
                Annuler
              </button>
            </p>
          ))}
        {ready &&
          pendingTeam &&
          !recovery &&
          page === 'challenge' &&
          (flow === 'team' || (!session && !flow && !pendingEvent)) &&
          (session ? (
            <TeamInviteClaim
              key={session.user.id + '|' + pendingTeam.edition + '|' + pendingTeam.code}
              invitation={pendingTeam}
              onDismiss={() => {
                dismissTeam()
                setPage('home')
              }}
              onJoined={joinedTeam}
            />
          ) : (
            <p className="notice">
              Connecte-toi ou crée un compte pour rejoindre l’équipe.{' '}
              <button type="button" className="link" onClick={dismissTeam}>
                Annuler l’invitation
              </button>
            </p>
          ))}
        {ready &&
          pendingBonus &&
          !recovery &&
          page === 'challenge' &&
          (flow === 'bonus' || (!session && !flow && !pendingEvent && !pendingTeam)) &&
          (session ? (
            <BonusClaim
              key={session.user.id + '|' + pendingBonus}
              token={pendingBonus}
              onDismiss={() => {
                dismissBonus()
                setPage('home')
              }}
              onClaimed={claimedBonus}
            />
          ) : (
            <p className="notice">Connecte-toi pour ajouter ton activité bonus.</p>
          ))}
        {page === 'help' ? (
          <HelpCenter onBack={closeHelp} />
        ) : flow ? null : page === 'privacy' ? (
          <PrivacyPolicy onBack={() => setPage(session ? 'account' : 'home')} />
        ) : !ready ? (
          <p>Chargement…</p>
        ) : managementPage && session && !recovery ? (
          contextOwner !== session.user.id && !contextError ? (
            <p role="status">Vérification des droits d’accès…</p>
          ) : page === 'site-admin' && siteAdmin ? (
            <Suspense fallback={<p role="status">Chargement de l’administration du site…</p>}>
              <SiteAdminPanel
                key={session.user.id}
                userId={session.user.id}
                onHomeSaved={loadHome}
                onChange={async () => {
                  await loadChallenges()
                  setDataRevision((v) => v + 1)
                }}
              />
            </Suspense>
          ) : page === 'event-admin' && eventAdmin ? (
            <>
              <section className="management-heading">
                <div>
                  <h2 className="section-title section-title-blue">
                    <Glyph name="trophy" /> Gestion des événements
                  </h2>
                  {managedEdition && (
                    <p className="sub">
                      {formatDateRange(managedEdition.starts_on, managedEdition.ends_on)}
                    </p>
                  )}
                </div>
                {managedEditions.length > 0 && (
                  <label className="edition-picker management-edition">
                    <span>Événement à gérer</span>
                    <select
                      aria-label="Événement à gérer"
                      value={managedId}
                      onChange={(e) => setEventAdminId(e.target.value)}
                    >
                      {groupEventKinds(managedEditions).map((group) => (
                        <optgroup key={group.type} label={group.label}>
                          {group.events.map((event) => (
                            <option key={event.id} value={event.id}>
                              {editionOptionLabel(event, true)}
                            </option>
                          ))}
                        </optgroup>
                      ))}
                    </select>
                  </label>
                )}
              </section>
              <Suspense fallback={<p role="status">Chargement de la gestion des événements…</p>}>
                <AdminPanel
                  key={session.user.id + '|' + siteAdmin + '|' + managedId}
                  cid={managedId}
                  week={weekStart(today())}
                  globalAdmin={siteAdmin}
                  editions={managedEditions}
                  onDraftCreated={async (id) => {
                    const uid = session.user.id
                    const data = await loadChallenges()
                    if (userScope.current !== uid) return
                    if (!data?.some((event) => event.id === id))
                      throw Error(
                        'Brouillon créé, mais la liste des événements n’a pas pu être actualisée.'
                      )
                    setEventAdminId(id)
                    setDataRevision((v) => v + 1)
                  }}
                  onChange={async () => {
                    await loadChallenges()
                    setDataRevision((v) => v + 1)
                  }}
                />
              </Suspense>
            </>
          ) : (
            <section>
              <h2>Accès indisponible</h2>
              <p>{contextError || 'Tu n’as pas accès à cet espace de gestion.'}</p>
              {contextError && (
                <button
                  className="outline"
                  onClick={() => void loadChallenges().catch(reportError)}
                >
                  Réessayer
                </button>
              )}
              <button className="outline" onClick={() => setPage('home')}>
                Retour à l’accueil
              </button>
            </section>
          )
        ) : page === 'sport-overview' && session && !recovery ? (
          <Suspense fallback={<p role="status">Chargement du bilan…</p>}>
            <PersonalSportOverview
              key={session.user.id}
              onOpen={openEvent}
              onBack={() => setPage('home')}
            />
          </Suspense>
        ) : page === 'account' && session && !recovery ? (
          <AccountPrivacy
            key={session.user.id}
            email={session.user.email ?? ''}
            accountName={profileName}
            onRenamed={(name) => {
              if (userScope.current === session.user.id) {
                setProfileName(name)
                setDataRevision((v) => v + 1)
              }
            }}
            onBack={() => setPage('challenge')}
            onPolicy={() => setPage('privacy')}
            onEdition={(id) =>
              void run(async () => {
                const uid = session.user.id
                await loadChallenges(id)
                if (userScope.current === uid) {
                  setTab('Accueil')
                  setPage('challenge')
                }
              })
            }
            suspended={suspended}
          />
        ) : page === 'home' && !recovery ? (
          <div className="home-page">
            <Landing
              content={home}
              connected={!!session}
              name={session && contextOwner === session.user.id ? profileName : undefined}
              onContinue={() => {
                setAuthMode('signup')
                setAuthFeedback(null)
                setAuthDetail('')
                setPage('challenge')
              }}
              onDiscover={() =>
                document.getElementById('discover-events')?.scrollIntoView({ behavior: 'smooth' })
              }
            />
            <div id="event-portal">
              <EventPortal
                calendarDate={calendarDate}
                key={session?.user.id ?? 'guest'}
                contextLoading={!!session && contextOwner !== session.user.id && !contextError}
                contextError={contextError}
                onContextRetry={() => void loadChallenges().catch(reportError)}
                beforeFinished={<LandingVideo content={home} />}
                connected={!!session}
                mine={session ? visibleChallenges.filter((c) => c.enrolled) : []}
                onOpen={openEvent}
                onInvite={(invitation) => {
                  if (
                    session &&
                    invitation.event &&
                    !invitation.code &&
                    visibleChallenges.some(
                      (c) => c.id === invitation.event && c.access_mode !== 'private'
                    )
                  )
                    openEvent(invitation.event)
                  else inviteEvent(invitation)
                }}
                revision={dataRevision}
              />
            </div>
          </div>
        ) : !db ? (
          <>
            <section className="hero">
              <small>VERSION DE PRÉVISUALISATION</small>
              <h1>Toutes les activités comptent.</h1>
              <p>
                Connecte Supabase pour activer les comptes, les équipes et les classements. Aucun
                score n'est enregistré dans cette prévisualisation.
              </p>
            </section>
            <section>
              <h2 className="section-title section-title-blue">
                <Glyph name="rules" />
                Barèmes provisoires
              </h2>
              <RuleTable rules={demoRules} />
            </section>
          </>
        ) : !session || recovery ? (
          <section className="auth">
            <div className="auth-kicker">
              <BrandBolt size={18} /> TON CHALLENGE COMMENCE ICI
            </div>
            <h1>
              {recovery
                ? 'Nouveau mot de passe'
                : authFeedback === 'waiting'
                  ? 'Confirmation du compte'
                  : authMode === 'signup'
                    ? 'Créer un compte'
                    : authMode === 'reset'
                      ? 'Réinitialiser le mot de passe'
                      : 'Bienvenue!'}
            </h1>
            {authFeedback === 'waiting' && !recovery ? (
              <div className="auth-confirmation">
                <div className="auth-feedback-icon">
                  <Glyph name="check" size={30} />
                </div>
                <h2>Vérifie ta boîte de réception</h2>
                <p>
                  Si une confirmation est nécessaire, un courriel a été envoyé à l’adresse
                  ci-dessous. Clique sur le lien de confirmation pour revenir sur ZeChallenge.
                </p>
                <label>
                  Adresse courriel
                  <input
                    type="email"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    autoComplete="email"
                  />
                </label>
                <p className="sub">
                  Vérifie aussi tes courriels indésirables. Le lien est utilisable une seule fois.
                </p>
                {authDetail && (
                  <p role="status" className="notice">
                    {authDetail}
                  </p>
                )}
                <form onSubmit={verifyEmailCode}>
                  <label>
                    Tu as reçu un code de confirmation?
                    <input
                      inputMode="numeric"
                      autoComplete="one-time-code"
                      value={emailCode}
                      onChange={(e) =>
                        setEmailCode(e.target.value.replace(/[^0-9]/g, '').slice(0, 10))
                      }
                      placeholder="Code reçu par courriel"
                    />
                  </label>
                  <button
                    className="outline"
                    disabled={busy || !email.trim() || !/^\d{6,10}$/.test(emailCode)}
                  >
                    Confirmer le code
                  </button>
                </form>
                <button type="button" className="link" onClick={continueAuth}>
                  Retour à la connexion
                </button>
              </div>
            ) : (
              <>
                <form onSubmit={auth}>
                  {authMode === 'signup' && !recovery && (
                    <label>
                      Nom affiché
                      <input
                        required
                        maxLength={60}
                        value={signupName}
                        onChange={(e) => setSignupName(e.target.value)}
                      />
                    </label>
                  )}
                  {!recovery && (
                    <label>
                      Courriel
                      <input
                        type="email"
                        required
                        value={email}
                        onChange={(e) => setEmail(e.target.value)}
                      />
                    </label>
                  )}
                  {(authMode !== 'reset' || recovery) && (
                    <label>
                      Mot de passe
                      <input
                        type="password"
                        required
                        minLength={8}
                        value={password}
                        onChange={(e) => setPassword(e.target.value)}
                        autoComplete={
                          authMode === 'signup' || recovery ? 'new-password' : 'current-password'
                        }
                      />
                    </label>
                  )}
                  {authMode === 'signup' && !recovery && (
                    <p className="sub">
                      En créant un compte, tu peux consulter la{' '}
                      <button type="button" className="link" onClick={() => setPage('privacy')}>
                        politique de confidentialité
                      </button>{' '}
                      et comprendre le partage de tes activités.
                    </p>
                  )}
                  <button disabled={busy}>
                    {recovery
                      ? 'Modifier'
                      : authMode === 'signup'
                        ? 'S’inscrire'
                        : authMode === 'reset'
                          ? 'Envoyer le lien'
                          : 'Se connecter'}
                  </button>
                </form>
                {!recovery && (
                  <div className="links">
                    <button onClick={() => setAuthMode(authMode === 'login' ? 'signup' : 'login')}>
                      {authMode === 'login' ? 'Créer un compte' : 'Connexion'}
                    </button>
                    <button onClick={() => setAuthMode('reset')}>Mot de passe oublié</button>
                  </div>
                )}
              </>
            )}
          </section>
        ) : challenge?.event_type === 'program' && enrolled && !suspended ? (
          <Suspense fallback={<p role="status">Chargement du programme…</p>}>
            <ProgramParticipant
              key={session.user.id + '|' + challenge.id}
              event={challenge}
              userId={session.user.id}
              enrolledEvents={visibleChallenges}
              onChanged={() => setDataRevision((v) => v + 1)}
            />
          </Suspense>
        ) : (
          <>
            <div className="toolbar member-toolbar">
              <div className="member-toolbar-top">
                <div className="member-edition-context">
                  <small className="eyebrow">{enrolled ? 'ESPACE PARTICIPANT' : 'ÉVÉNEMENT'}</small>
                  {challenge && (
                    <>
                      <span className="member-edition-emblem">
                        <Medal
                          icon={challenge.emblem ?? 'trophy:neutral'}
                          size={32}
                          showTitle={false}
                        />
                      </span>
                      <strong>{challenge.name}</strong>
                      {tab === 'Activités' &&
                        (challenge.status === 'closed' || challenge.archived) && (
                          <Status status="closed" />
                        )}
                      <span className="member-edition-separator" aria-hidden="true">
                        -
                      </span>
                      <span className="member-edition-dates">
                        {formatDateRange(challenge.starts_on, challenge.ends_on)}
                      </span>
                    </>
                  )}
                </div>
                {challenge &&
                  showEditionStatus(challenge, canManage) &&
                  !(
                    (tab === 'Accueil' || tab === 'Activités') &&
                    (challenge.status === 'closed' || challenge.archived)
                  ) && (
                    <div className="member-edition-status">
                      <Status status={challenge.status} archived={challenge.archived} />
                    </div>
                  )}
              </div>
              {!enrolled && challenge?.motto?.trim() && (
                <p className="member-event-motto">{challenge.motto}</p>
              )}
              {enrolled && (
                <>
                  <div className="member-toolbar-intro">
                    <h1>
                      Bonjour
                      {(dataReady ? membership?.display_name : undefined) || profileName
                        ? ' ' + ((dataReady ? membership?.display_name : undefined) || profileName)
                        : ''}
                      !
                    </h1>
                    <p className="sub">
                      {challenge?.motto?.trim() || 'Toutes les activités comptent.'}
                    </p>
                  </div>
                  <div className="member-toolbar-right">
                    <div className="greeting-actions">
                      {dataReady && membership && (
                        <button className="outline" onClick={() => openProfile(session.user.id)}>
                          Mon profil
                        </button>
                      )}
                      {dataReady && membership && canAdd && !suspended && (
                        <button
                          onClick={() => {
                            setEditingActivityId('')
                            setActivityQuantity('')
                            clearGroup()
                            setTab('Activités')
                          }}
                        >
                          <Glyph name="plus" size={18} /> Ajouter une activité
                        </button>
                      )}
                    </div>
                  </div>
                </>
              )}
            </div>
            {enrolled && (
              <MainNav tab={tab === 'Profil équipe' ? 'Classements' : tab} onChange={setTab} />
            )}
            {suspended && contextOwner === session.user.id ? (
              <section>
                <h2>Compte suspendu</h2>
                <p>Contacte le responsable du site pour réactiver ton compte.</p>
              </section>
            ) : !challenge ? (
              <section>
                {contextError ? (
                  <p role="alert">
                    {contextError}{' '}
                    <button
                      className="link"
                      onClick={() => void loadChallenges().catch(reportError)}
                    >
                      Réessayer
                    </button>
                  </p>
                ) : contextOwner !== session.user.id ? (
                  <p role="status">Chargement des événements…</p>
                ) : (
                  <Empty
                    title="Aucun challenge publié"
                    description="Une édition sera disponible dès sa publication."
                  />
                )}
              </section>
            ) : !enrolled ? (
              <section className="edition-intro-card">
                <div className="edition-intro-heading">
                  <div className="event-card-heading">
                    <Medal
                      icon={challenge.emblem ?? 'trophy:neutral'}
                      size={48}
                      showTitle={false}
                    />
                    <h2>{challenge.name}</h2>
                  </div>
                  {finished && <Status status="closed" />}
                </div>
                <p className="sub">
                  {formatDateRange(challenge.starts_on, challenge.ends_on, ' au ')}
                  {challenge.participant_count != null
                    ? ' · ' +
                      fmt(challenge.participant_count) +
                      ' participant' +
                      (challenge.participant_count === 1 ? '' : 's')
                    : ''}
                </p>
                {challenge.description?.trim() && <p>{challenge.description}</p>}
                {challenge.has_regulation &&
                  challenge.access_mode !== 'private' &&
                  challenge.outsider_preview !== false &&
                  challenge.listed !== false &&
                  challenge.status !== 'draft' && (
                    <EventRegulation key={challenge.id} id={challenge.id} revision={dataRevision} />
                  )}
                <p>
                  {canEnroll
                    ? challenge.event_type === 'program'
                      ? 'Inscris-toi pour retrouver le calendrier, le détail des séances et ton suivi d’entraînement.'
                      : 'Inscris-toi pour accéder aux activités, classements et autres fonctionnalités du challenge.'
                    : challenge.status === 'draft'
                      ? 'Cette édition n’est pas encore publiée.'
                      : finished
                        ? 'Cette édition est clôturée.'
                        : challenge.registration_open === false
                          ? 'Les inscriptions sont fermées.'
                          : challenge.access_mode === 'private'
                            ? 'Une invitation est nécessaire pour rejoindre cet événement.'
                            : 'Les inscriptions sont indisponibles.'}
                </p>
                <div className="admin-actions">
                  {canEnroll && (
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        mutate(
                          async () =>
                            unwrapResult(await db!.rpc('enroll', { p_challenge: challengeId })),
                          'Inscription effectuée.'
                        )
                      }
                    >
                      M’inscrire à cette édition
                    </button>
                  )}
                  <button type="button" className="outline" onClick={() => setPage('home')}>
                    Retour aux événements
                  </button>
                </div>
              </section>
            ) : (
              <>
                {tab === 'Accueil' && (
                  <section className="edition-intro-card">
                    <div className="edition-intro-heading">
                      <div className="event-card-heading">
                        <Medal
                          icon={challenge.emblem ?? 'trophy:neutral'}
                          size={48}
                          showTitle={false}
                        />
                        <h2>{challenge.name}</h2>
                      </div>
                      {(challenge.status === 'closed' || challenge.archived) && (
                        <Status status="closed" />
                      )}
                    </div>
                    {challenge.description?.trim() && <p>{challenge.description}</p>}
                    {challenge.has_regulation && (
                      <EventRegulation
                        key={challenge.id}
                        id={challenge.id}
                        revision={dataRevision}
                      />
                    )}
                  </section>
                )}
                {!dataReady && (
                  <p
                    className={dataError ? 'admin-error' : 'sub'}
                    role={dataError ? 'alert' : 'status'}
                  >
                    {dataError || (loading ? 'Chargement de l’édition…' : 'Données non chargées.')}{' '}
                    <button
                      className="link"
                      disabled={loading}
                      onClick={() => void refresh(challengeId).catch(() => {})}
                    >
                      Réessayer
                    </button>
                  </p>
                )}
                {dataReady && !membership && (
                  <section>
                    <h2 className="section-title section-title-green">
                      <Glyph name="plus" />
                      Participer au challenge
                    </h2>
                    {canEnroll ? (
                      <button
                        disabled={participantBusy}
                        onClick={() =>
                          mutate(
                            async () =>
                              unwrapResult(await db!.rpc('enroll', { p_challenge: challengeId })),
                            'Inscription effectuée.'
                          )
                        }
                      >
                        M’inscrire à cette édition
                      </button>
                    ) : (
                      <p>
                        {challenge.status === 'draft'
                          ? 'Cette édition n’est pas encore publiée.'
                          : challenge.archived || challenge.status === 'closed'
                            ? 'Cette édition est clôturée.'
                            : 'La date de fin de cette édition est passée (' +
                              challenge.ends_on +
                              '). Les inscriptions sont fermées.'}
                      </p>
                    )}
                  </section>
                )}
                {tab === 'Accueil' && dataReady && membership && (
                  <>
                    {refreshError && (
                      <p role="alert" className="admin-error">
                        {refreshError}{' '}
                        <button
                          type="button"
                          className="link"
                          onClick={() => run(() => refreshRankings(challengeId, true))}
                        >
                          Réessayer
                        </button>
                      </p>
                    )}
                    <div className="metrics">
                      <section className="hero score-card">
                        <div className="metric-top">
                          <small>
                            {challenge.visual_style === 'journal' ? 'Mes points' : 'POINTS CUMULÉS'}
                          </small>
                          <Glyph name="bolt" size={24} />
                        </div>
                        <div className="score-value">
                          {viewReady && dashboard?.points != null
                            ? fmt(Number(dashboard.points))
                            : '-'}
                          <span> pts</span>
                        </div>
                        {viewReady && dashboard?.daily_points != null && (
                          <p
                            className="daily-change"
                            title="Points attribués aux activités et bonus datés d’aujourd’hui, heure de Montréal"
                          >
                            {dailyPoints(dashboard.daily_points)}
                          </p>
                        )}
                        {canAdd && !suspended && (
                          <button
                            className="hero-action"
                            onClick={() => {
                              setEditingActivityId('')
                              setActivityQuantity('')
                              clearGroup()
                              setTab('Activités')
                            }}
                          >
                            <Glyph name="plus" size={18} /> Ajouter une activité
                          </button>
                        )}
                      </section>
                      <section className="metric-card metric-week">
                        <div className="metric-top">
                          <small>
                            {challenge.visual_style === 'journal'
                              ? 'Mon classement'
                              : 'CLASSEMENT INDIVIDUEL'}
                          </small>
                          <Glyph name="trophy" />
                        </div>
                        <div className="metric-value">
                          {viewReady && dashboard?.rank != null ? dashboard.rank : '-'}
                          {viewReady && dashboard?.participant_count != null && (
                            <span> / {dashboard.participant_count}</span>
                          )}
                        </div>
                        {viewReady && dashboard?.rank_change != null && (
                          <p
                            className={
                              'daily-change ' +
                              (Number(dashboard.rank_change) > 0
                                ? 'chrono-rank-up'
                                : Number(dashboard.rank_change) < 0
                                  ? 'chrono-rank-down'
                                  : 'chrono-rank-stable')
                            }
                            title="Comparaison avec le classement de référence du jour"
                          >
                            {dailyRank(dashboard.rank_change)}
                          </p>
                        )}
                        <button
                          className="outline"
                          onClick={() => {
                            setRankMode('total')
                            setTab('Classements')
                          }}
                        >
                          Classement
                        </button>
                      </section>
                      <section className="metric-card metric-team">
                        <div className="metric-top">
                          <small>
                            {challenge.visual_style === 'journal' ? 'Mon équipe' : 'MON ÉQUIPE'}
                          </small>
                          {team ? (
                            <Medal icon={team.emblem ?? 'team:neutral'} size={32} />
                          ) : (
                            <Glyph name="team" />
                          )}
                        </div>
                        <h2>{team?.name ?? 'Sans équipe'}</h2>
                        {viewReady && team && dashboard?.team?.team_id === team.id && (
                          <>
                            <div className="metric-value team-score">
                              {fmt(Number(dashboard.team.points))}
                              <span> pts</span>
                            </div>
                            {dashboard.team.daily_points != null && (
                              <p className="daily-change">
                                {dailyPoints(dashboard.team.daily_points)}
                              </p>
                            )}
                            {dashboard.team.rank != null && (
                              <p>
                                {dashboard.team.rank} / {dashboard.team.team_count} équipes
                                {dashboard.team.rank_change != null && (
                                  <>
                                    <br />
                                    {dailyRank(dashboard.team.rank_change)}
                                  </>
                                )}
                              </p>
                            )}
                          </>
                        )}
                        {!team && <p>Rejoins une équipe pour jouer ensemble.</p>}
                        <button className="outline" onClick={() => setTab('Équipe')}>
                          Mon équipe
                        </button>
                      </section>
                    </div>
                    <div className="dashboard-achievements">
                      <article className="dashboard-achievement">
                        <span className="achievement-icon">
                          <Glyph name="trophy" size={24} />
                        </span>
                        <div>
                          <small>Quotas atteints</small>
                          <strong>{(viewReady ? dashboard?.quota_count : null) ?? '-'}</strong>
                        </div>
                      </article>
                      <article className="dashboard-achievement reward">
                        <span className="achievement-icon">
                          <Glyph name="bolt" size={24} />
                        </span>
                        <div>
                          <div className="bonus-card-heading">
                            <small>Points bonus</small>
                            <button
                              type="button"
                              className="link bonus-shortcut"
                              onClick={goToBonuses}
                            >
                              Voir les bonus
                            </button>
                          </div>
                          <strong>
                            {viewReady && dashboard?.bonus_total != null
                              ? '+' + fmt(Number(dashboard.bonus_total))
                              : '-'}{' '}
                            pts
                          </strong>
                        </div>
                      </article>
                    </div>
                    {viewReady && (
                      <FeaturedEvents
                        bonuses={dashboard?.featured_bonuses ?? []}
                        today={today()}
                        onRules={goToBonuses}
                      />
                    )}
                    {finished && (
                      <SportRecap
                        key={session.user.id + '|' + challengeId + '|final'}
                        event={challenge}
                        final
                        revision={dataRevision}
                        participantName={membership?.display_name ?? profileName}
                      />
                    )}
                    <SportRecap
                      key={session.user.id + '|' + challengeId + '|weekly|' + finished}
                      event={challenge}
                      defaultOpen={!finished}
                      revision={dataRevision}
                    />
                    <ActivityFeed
                      key={session.user.id + '|' + challengeId}
                      cid={challengeId}
                      revision={dataRevision}
                      archived={challenge.archived}
                      rows={viewReady ? dashboard?.activity_feed : undefined}
                      userId={session.user.id}
                      loading={!viewReady && !refreshError}
                      error={!!refreshError}
                      onRetry={() => run(() => refreshRankings(challengeId, true))}
                      onProfile={openProfile}
                      onTeam={(id) => (id === team?.id ? setTab('Équipe') : openTeamProfile(id))}
                    />
                  </>
                )}
                {tab === 'Profil équipe' &&
                  dataReady &&
                  (teamProfileId ? (
                    <Suspense fallback={<p role="status">Chargement du profil d’équipe…</p>}>
                      <TeamProfile
                        onFinalRanking={() => {
                          setRankMode('total')
                          setTab('Classements')
                        }}
                        key={
                          session.user.id +
                          '|' +
                          challengeId +
                          '|' +
                          teamProfileId +
                          '|' +
                          dataRevision
                        }
                        cid={challengeId}
                        teamId={teamProfileId}
                        week={selectedWeek}
                        currentWeek={weekStart(today())}
                        finished={finished}
                        onWeek={(d) => setSelectedWeek(weekStart(d))}
                        onProfile={openProfile}
                        onBack={() => setTab('Classements')}
                        own={team?.id === teamProfileId}
                        onOwn={() => setTab('Équipe')}
                      />
                    </Suspense>
                  ) : (
                    <section>
                      <p>Choisis une équipe dans le classement.</p>
                      <button
                        type="button"
                        className="outline"
                        onClick={() => setTab('Classements')}
                      >
                        Voir les classements
                      </button>
                    </section>
                  ))}
                {tab === 'Profil' && dataReady && (
                  <Suspense fallback={<p role="status">Chargement du profil…</p>}>
                    <ParticipantProfile
                      key={
                        session.user.id +
                        '|' +
                        challengeId +
                        '|' +
                        (profileId || session.user.id) +
                        '|' +
                        dataRevision
                      }
                      cid={challengeId}
                      plannedEnd={challenge?.ends_on}
                      userId={profileId || session.user.id}
                      week={selectedWeek}
                      viewerId={session.user.id}
                      onVisibilityChanged={() => {
                        if (userScope.current === session.user.id) setDataRevision((v) => v + 1)
                      }}
                      onRenamed={(name) => {
                        if (userScope.current === session.user.id) {
                          if (scope.current === key)
                            setMembership((old) => (old ? { ...old, display_name: name } : old))
                          setDataRevision((v) => v + 1)
                        }
                      }}
                    />
                  </Suspense>
                )}
                {tab === 'Activités' && dataReady && (
                  <>
                    {dataError && (
                      <p role="alert" className="admin-error">
                        L’historique n’a pas pu être actualisé. {dataError}
                      </p>
                    )}
                    {refreshError && (
                      <p role="alert" className="admin-error">
                        {refreshError}{' '}
                        <button
                          type="button"
                          className="link"
                          onClick={() => void refreshRankings(challengeId, true).catch(() => {})}
                        >
                          Réessayer
                        </button>
                      </p>
                    )}
                    <section className="activity-form">
                      <h2 className="section-title section-title-green">
                        <Glyph name="activity" />{' '}
                        {editingActivityId ? 'Modifier une activité' : 'Ajouter une activité'}
                      </h2>
                      {dataReady && membership && (editingActivityId ? canEdit : canAdd) ? (
                        <form onSubmit={save} aria-busy={busy}>
                          <div className="fields">
                            <label>
                              <span className="sport-name">
                                <SportIcon label={activeRule?.label ?? ''} /> Activité
                              </span>
                              <select
                                required
                                disabled={busy}
                                value={ruleId}
                                onChange={(e) => setRuleId(e.target.value)}
                              >
                                {rules.map((r) => (
                                  <option key={r.id} value={r.id}>
                                    {r.label}
                                  </option>
                                ))}
                              </select>
                            </label>
                            <label>
                              Date
                              <input
                                type="date"
                                required
                                disabled={busy}
                                min={challenge.starts_on}
                                max={today() < challenge.ends_on ? today() : challenge.ends_on}
                                value={activityDate}
                                onChange={(e) => setActivityDate(e.target.value)}
                              />
                            </label>
                            <label>
                              Quantité ({activeRule?.unit})
                              <input
                                type="number"
                                min="0.0001"
                                max="1000000"
                                step="any"
                                required
                                disabled={busy}
                                value={activityQuantity}
                                onChange={(e) => setActivityQuantity(e.target.value)}
                              />
                            </label>
                          </div>
                          {activeRule && intensityDescription(activeRule.label) && (
                            <p className="intensity-help">
                              {intensityDescription(activeRule.label)} Utilise le barème spécifique
                              du sport s’il existe, sans double déclaration.
                            </p>
                          )}
                          {(team || originalGroupIds.length > 0) && (
                            <fieldset className="group-field">
                              <legend>Activité en groupe</legend>
                              <div className="group-peers">
                                {!peersReady && <p className="sub">Chargement des coéquipiers…</p>}
                                {peers.map((p) => (
                                  <label key={p.id} className="check-label">
                                    <input
                                      type="checkbox"
                                      checked={groupIds.includes(p.id)}
                                      disabled={
                                        busy || (!groupIds.includes(p.id) && groupIds.length >= 50)
                                      }
                                      onChange={(e) =>
                                        setGroupIds((old) =>
                                          e.target.checked
                                            ? [...new Set([...old, p.id])]
                                            : old.filter((id) => id !== p.id)
                                        )
                                      }
                                    />
                                    {p.name}
                                  </label>
                                ))}
                                {historicalPeers.map((id, i) => (
                                  <label key={id} className="check-label">
                                    <input
                                      type="checkbox"
                                      checked
                                      disabled={busy}
                                      onChange={() =>
                                        setGroupIds((old) => old.filter((x) => x !== id))
                                      }
                                    />
                                    Ancien coéquipier {i + 1}
                                  </label>
                                ))}
                                {peersReady && !peers.length && !historicalPeers.length && (
                                  <p className="sub">Aucun autre coéquipier disponible.</p>
                                )}
                              </div>
                              {preview && preview.groupDelta > 0 && (
                                <div>
                                  <EarnedBonusTags
                                    bonuses={[
                                      { title: 'Bonus de groupe', points: preview.groupDelta }
                                    ]}
                                  />
                                </div>
                              )}
                            </fieldset>
                          )}
                          {!editingActivityId && (
                            <DeclarationTargets
                              selection={declarationTargets}
                              originName={challenge.name}
                              disabled={busy}
                              group={groupIds.length > 0}
                            />
                          )}
                          {preview && (
                            <div className="notice">
                              <strong>
                                {editingActivityId
                                  ? 'Variation du total'
                                  : 'Points supplémentaires'}
                                 : {preview.delta > 0 ? '+' : ''}
                                {fmt(preview.delta)} pts
                                {bonusLoading || bonusError ? ' (estimation)' : ''}
                              </strong>
                              {automaticRules.some(
                                (r) => r.enabled && r.criterion === 'team_points'
                              ) && (
                                <small>
                                  Les bonus collectifs sont recalculés après enregistrement.
                                </small>
                              )}
                            </div>
                          )}
                          <button
                            className="primary-action"
                            disabled={
                              participantBusy ||
                              !activeRule ||
                              !validQuantity ||
                              !validActivityDate ||
                              !groupValid ||
                              (!editingActivityId && declarationTargets.loading)
                            }
                          >
                            <Glyph name="check" size={18} />{' '}
                            {busy ? 'Enregistrement en cours…' : 'Enregistrer l’activité'}
                          </button>
                          {notice?.scope === noticeScope &&
                            notice.text.startsWith('Activité enregistrée') && (
                              <p className="notice" role="status">
                                {notice.text}
                              </p>
                            )}
                          {editingActivityId && (
                            <button
                              type="button"
                              className="outline"
                              disabled={busy}
                              onClick={() => {
                                setEditingActivityId('')
                                setActivityQuantity('')
                                clearGroup()
                              }}
                            >
                              Annuler
                            </button>
                          )}
                        </form>
                      ) : (
                        <p>Inscription et édition ouverte requises.</p>
                      )}
                    </section>
                    {membership && (
                      <section>
                        <h2 className="section-title section-title-green">
                          <Glyph name="activity" />
                          Détail des points hebdomadaires
                        </h2>
                        <label>
                          Semaine (lundi)
                          <input
                            type="date"
                            value={selectedWeek}
                            onChange={(e) => {
                              if (e.target.value) setSelectedWeek(weekStart(e.target.value))
                            }}
                          />
                        </label>
                        {!weeklyRows.length && (
                          <p className="sub">Aucune activité enregistrée cette semaine.</p>
                        )}
                        <div className="weekly-grid">
                          {weeklyRows.map(({ rule: r, quantity: q, points: p }) => {
                            const quota = quotaState(q, p, r)
                            const hasVolumeQuota = Number(r.full_rate_limit) > 0
                            return (
                              <article
                                key={r.id}
                                className={
                                  'sport-progress' +
                                  (dataReady && quota.reached ? ' sport-quota-complete' : '')
                                }
                              >
                                <div className="sport-top">
                                  <strong className="sport-name">
                                    <SportIcon label={r.label} />
                                    {r.label}
                                  </strong>
                                  <strong className="sport-points">{fmt(p)} pts</strong>
                                </div>
                                <p>
                                  {fmt(q)} {r.unit}
                                  {hasVolumeQuota
                                    ? ' / ' + fmt(Number(r.full_rate_limit)) + ' ' + r.unit
                                    : ''}
                                </p>
                                {hasVolumeQuota ? (
                                  <>
                                    <Progress
                                      value={q}
                                      limit={Number(r.full_rate_limit)}
                                      label={'Progression du quota hebdomadaire : ' + r.label}
                                    />
                                    <small
                                      className={quota.volume ? 'quota-reached-label' : undefined}
                                    >
                                      {quota.volume ? (
                                        <>
                                          <Glyph name="check" size={14} /> Quota atteint
                                        </>
                                      ) : (
                                        fmt(Math.max(0, Number(r.full_rate_limit) - q)) +
                                        ' ' +
                                        r.unit +
                                        ' avant le quota'
                                      )}
                                    </small>
                                  </>
                                ) : (
                                  <small>Sans quota hebdomadaire</small>
                                )}
                                {quota.pointCap && (
                                  <small className="cap-label quota-reached-label">
                                    <Glyph name="check" size={14} /> Plafond de points atteint
                                  </small>
                                )}
                              </article>
                            )
                          })}
                        </div>
                        {groupWeekly > 0 && <p>Bonus de groupe : +{fmt(groupWeekly)} pts</p>}
                        {bonusWeekly > 0 && <p>Activités bonus : +{fmt(bonusWeekly)} pts</p>}
                        {automaticWeekly > 0 && (
                          <p>Bonus automatiques : +{fmt(automaticWeekly)} pts</p>
                        )}
                        <p>
                          Total :{' '}
                          <strong>{fmt(activityWeekly + bonusWeekly + automaticWeekly)} pts</strong>
                        </p>
                        {bonusLoading && (
                          <p className="sub" role="status">
                            Actualisation des bonus… Le détail des activités est à jour.
                          </p>
                        )}
                        {bonusError && (
                          <p className="admin-error" role="alert">
                            {bonusError} Le total peut être provisoire.{' '}
                            <button
                              type="button"
                              className="link"
                              onClick={() => void refresh(challengeId, false, true).catch(() => {})}
                            >
                              Réessayer
                            </button>
                          </p>
                        )}
                      </section>
                    )}
                    <section>
                      <div className="section-heading">
                        <h2 className="section-title section-title-green">
                          <Glyph name="activity" />
                          {challenge.visual_style === 'journal'
                            ? 'Mon journal de séances'
                            : 'Mes activités'}
                        </h2>
                        <span className="count-chip">
                          {activities.length + bonusActivities.length}
                        </span>
                        <button
                          type="button"
                          className="link"
                          disabled={busy || loading}
                          onClick={() => void refresh(challengeId).catch(() => {})}
                        >
                          Actualiser
                        </button>
                      </div>
                      {activities.length > 0 && (
                        <div className="history-filters">
                          <label>
                            Filtrer par sport
                            <select
                              value={historyRule}
                              onChange={(e) => setHistoryRule(e.target.value)}
                            >
                              <option value="">Tous les sports</option>
                              {rules.map((r) => (
                                <option key={r.id} value={r.id}>
                                  {r.label}
                                </option>
                              ))}
                            </select>
                          </label>
                          <label className="check-label">
                            <input
                              type="checkbox"
                              checked={historyWeek}
                              onChange={(e) => setHistoryWeek(e.target.checked)}
                            />{' '}
                            Semaine sélectionnée
                          </label>
                        </div>
                      )}
                      {visibleActivities.length === 0 ? (
                        <Empty
                          title={
                            activities.length
                              ? 'Aucun résultat pour ces filtres'
                              : 'Aucune activité enregistrée'
                          }
                          description={
                            activities.length
                              ? 'Modifie les filtres pour afficher d’autres activités.'
                              : 'Tes activités apparaîtront ici après enregistrement.'
                          }
                        />
                      ) : (
                        <div className="scroll">
                          <table>
                            <thead>
                              <tr>
                                <th>Date</th>
                                <th>Activité</th>
                                <th>Quantité</th>
                                <th></th>
                              </tr>
                            </thead>
                            <tbody>
                              {visibleActivities.slice(0, historyLimit).map((a) => (
                                <tr
                                  key={a.id}
                                  className={
                                    viewReady && activityAwards.some((b) => b.activity_id === a.id)
                                      ? 'bonus-earned-row'
                                      : undefined
                                  }
                                >
                                  <td>{a.activity_date}</td>
                                  <td>
                                    <span className="sport-name">
                                      <SportIcon
                                        label={rules.find((r) => r.id === a.rule_id)?.label ?? ''}
                                      />
                                      {rules.find((r) => r.id === a.rule_id)?.label}
                                    </span>
                                    {!!a.group_member_ids?.length && (
                                      <small className="group-tag">En groupe</small>
                                    )}
                                    <EarnedBonusTags
                                      bonuses={
                                        viewReady
                                          ? activityAwards.filter((b) => b.activity_id === a.id)
                                          : []
                                      }
                                    />
                                  </td>
                                  <td>
                                    {fmt(a.quantity)} {rules.find((r) => r.id === a.rule_id)?.unit}
                                  </td>
                                  <td>
                                    {dataReady && canEdit && (
                                      <>
                                        <button
                                          disabled={participantBusy}
                                          className="link"
                                          onClick={() => {
                                            setEditingActivityId(a.id)
                                            setActivityDate(a.activity_date)
                                            setRuleId(a.rule_id)
                                            setActivityQuantity(String(a.quantity))
                                            setGroupIds(a.group_member_ids ?? [])
                                          }}
                                        >
                                          Modifier
                                        </button>
                                        <button
                                          className="link danger"
                                          disabled={participantBusy}
                                          onClick={() => {
                                            if (confirm('Supprimer cette activité?'))
                                              void deleteActivity(a.id)
                                          }}
                                        >
                                          Supprimer
                                        </button>
                                      </>
                                    )}
                                  </td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        </div>
                      )}
                      {visibleActivities.length > historyLimit && (
                        <div className="profile-load-more">
                          <button
                            type="button"
                            className="outline"
                            onClick={() => setHistoryLimit((v) => v + 10)}
                          >
                            Charger plus
                          </button>
                          <small>
                            {Math.min(historyLimit, visibleActivities.length)} /{' '}
                            {visibleActivities.length} activités
                          </small>
                        </div>
                      )}
                    </section>
                    <section>
                      <div className="section-heading bonus-history-heading">
                        <h2 className="section-title section-title-gold">
                          <Glyph name="bolt" />
                          Mes activités bonus
                        </h2>
                        <button type="button" className="link bonus-shortcut" onClick={goToBonuses}>
                          Voir les bonus
                        </button>
                      </div>
                      {sortedBonusHistory.length > 0 ? (
                        <div className="scroll">
                          <table>
                            <thead>
                              <tr>
                                <th>Date</th>
                                <th>Bonus</th>
                                <th>Points</th>
                              </tr>
                            </thead>
                            <tbody>
                              {sortedBonusHistory.slice(0, bonusHistoryLimit).map((b) => (
                                <tr key={b.id}>
                                  <td>{b.activity_date}</td>
                                  <td>{b.title}</td>
                                  <td>+{fmt(b.points)} pts</td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        </div>
                      ) : (
                        <p>Aucun bonus obtenu pour le moment.</p>
                      )}
                      {sortedBonusHistory.length > bonusHistoryLimit && (
                        <div className="profile-load-more">
                          <button
                            type="button"
                            className="outline"
                            onClick={() => setBonusHistoryLimit((v) => v + 10)}
                          >
                            Charger plus
                          </button>
                          <small>
                            {Math.min(bonusHistoryLimit, sortedBonusHistory.length)} /{' '}
                            {sortedBonusHistory.length} bonus
                          </small>
                        </div>
                      )}
                    </section>
                  </>
                )}
                {tab === 'Classements' && dataReady && (
                  <>
                    {refreshError && (
                      <p role="alert" className="admin-error">
                        {refreshError}
                      </p>
                    )}
                    <div className="ranking-filters">
                      <div className="ranking-mode-tabs" role="group" aria-label="Classer par">
                        {[
                          ['total', 'Général'],
                          ['week', 'Hebdomadaire'],
                          ['quotas', 'Quotas']
                        ].map(([value, label]) => (
                          <button
                            key={value}
                            type="button"
                            className="outline"
                            aria-pressed={rankMode === value}
                            onClick={() => setRankMode(value)}
                          >
                            {label}
                          </button>
                        ))}
                      </div>
                      <label>
                        Semaine (lundi)
                        <input
                          type="date"
                          value={selectedWeek}
                          onChange={(e) => {
                            if (e.target.value) setSelectedWeek(weekStart(e.target.value))
                          }}
                        />
                      </label>
                      <button
                        type="button"
                        className="outline ranking-refresh"
                        title="Actualiser les classements"
                        aria-label="Actualiser les classements"
                        disabled={busy || loading}
                        onClick={() => run(() => refreshRankings(challengeId, true))}
                      >
                        <Glyph name="refresh" size={18} />
                      </button>
                    </div>
                    <div className="ranking-display-filters">
                      <small>Afficher</small>
                      <div
                        className="ranking-mode-tabs ranking-display-tabs"
                        role="group"
                        aria-label="Affichage du classement"
                      >
                        {(
                          [
                            ['top', 'Top 10'],
                            ['near', 'Autour de moi'],
                            ['all', 'Tous']
                          ] as const
                        ).map(([value, label]) => (
                          <button
                            key={value}
                            type="button"
                            className="outline"
                            aria-pressed={rankView === value}
                            onClick={() => setRankView(value)}
                          >
                            {label}
                          </button>
                        ))}
                      </div>
                    </div>
                    <section>
                      <h2 className="section-title section-title-gold">
                        <Glyph name="trophy" />
                        Classement individuel
                      </h2>
                      {viewReady ? (
                        ranking(individual, true)
                      ) : (
                        <p className="sub">
                          {refreshError ? 'Classement indisponible.' : 'Chargement du classement…'}
                        </p>
                      )}
                    </section>
                    <section>
                      <h2 className="section-title section-title-blue">
                        <Glyph name="team" />
                        Classement par équipe
                      </h2>
                      {challenge.team_scoring === 'average' && (
                        <p>
                          Moyenne des points des membres, à laquelle s’ajoutent les bonus
                          collectifs.
                        </p>
                      )}
                      {viewReady ? (
                        ranking(teams)
                      ) : (
                        <p className="sub">
                          {refreshError ? 'Classement indisponible.' : 'Chargement du classement…'}
                        </p>
                      )}
                    </section>
                  </>
                )}
                {tab === 'Équipe' && dataReady && (
                  <section>
                    <h2 className="team-title section-title section-title-blue">
                      <Glyph name="team" />
                      Mon équipe
                    </h2>
                    {team ? (
                      <>
                        <TeamIdentity
                          key={
                            challengeId +
                            '|' +
                            team.id +
                            '|' +
                            (team.emblem ?? '') +
                            '|' +
                            (team.motto ?? '')
                          }
                          team={team}
                          members={
                            viewReady && teamDetails?.team_id === team.id ? teamDetails.members : []
                          }
                          onProfile={openProfile}
                          editable={canEdit && challenge.ends_on >= today()}
                          disabled={participantBusy}
                          onSave={(emblem, motto) =>
                            mutate(
                              async () =>
                                unwrapResult(
                                  await db!.rpc('set_my_team_identity', {
                                    p_challenge: challengeId,
                                    p_emblem: emblem,
                                    p_motto: motto
                                  })
                                ),
                              'Identité de l’équipe enregistrée.'
                            )
                          }
                        />
                        <label>
                          Semaine affichée (lundi)
                          <input
                            type="date"
                            value={selectedWeek}
                            onChange={(e) => {
                              if (e.target.value) setSelectedWeek(weekStart(e.target.value))
                            }}
                          />
                        </label>
                        {refreshError && (
                          <p className="admin-error" role="alert">
                            {refreshError}{' '}
                            <button
                              type="button"
                              className="link"
                              onClick={() => run(() => refreshRankings(challengeId, true))}
                            >
                              Réessayer
                            </button>
                          </p>
                        )}
                        {viewReady && teamDetails?.team_id === team.id ? (
                          <TeamOverview
                            details={teamDetails}
                            userId={session.user.id}
                            onProfile={openProfile}
                            collective={
                              <TeamCollective
                                details={teamDetails}
                                week={selectedWeek}
                                currentWeek={weekStart(today())}
                                onWeek={setSelectedWeek}
                                onProfile={openProfile}
                                finished={finished}
                                onRanking={() => {
                                  setRankMode('total')
                                  setTab('Classements')
                                }}
                              />
                            }
                            chart={
                              <TeamTimeline
                                key={
                                  session.user.id +
                                  '|' +
                                  challengeId +
                                  '|' +
                                  team.id +
                                  '|' +
                                  dataRevision
                                }
                                cid={challengeId}
                                teamId={team.id}
                                finished={finished}
                              />
                            }
                          />
                        ) : (
                          <p>
                            {refreshError
                              ? 'Scores de l’équipe indisponibles.'
                              : 'Chargement des scores de l’équipe…'}
                          </p>
                        )}
                        {canJoinTeam && (
                          <div className="team-invite-bottom">
                            <h3>Inviter un membre</h3>
                            <div className="invite-box">
                              <label>
                                Code d’invitation
                                <input
                                  readOnly
                                  value={team.invite_code}
                                  onFocus={(e) => e.target.select()}
                                />
                              </label>
                              <button
                                className="outline"
                                onClick={() =>
                                  run(async () => {
                                    if (!navigator.clipboard)
                                      throw Error(
                                        'Copie indisponible : sélectionne le code manuellement.'
                                      )
                                    await navigator.clipboard.writeText(team.invite_code)
                                    showSuccess('Code d’invitation copié.')
                                  })
                                }
                              >
                                <Glyph name="copy" size={18} /> Copier
                              </button>
                            </div>
                            <TeamInviteShare
                              key={challengeId + '|' + team.id + '|' + team.invite_code}
                              edition={challengeId}
                              code={team.invite_code}
                            />
                            <p>Le choix d’équipe est définitif pour cette édition.</p>
                          </div>
                        )}
                      </>
                    ) : dataReady && membership && canJoinTeam ? (
                      <>
                        <p>Une fois ton équipe choisie, tu ne pourras plus en changer.</p>
                        <form
                          onSubmit={(e) => {
                            e.preventDefault()
                            mutate(
                              async () =>
                                unwrapResult(
                                  await db!.rpc('create_team', {
                                    p_challenge: challengeId,
                                    p_name: teamName
                                  })
                                ),
                              'Équipe créée.'
                            )
                          }}
                        >
                          <label>
                            Créer une équipe
                            <input
                              required
                              maxLength={60}
                              value={teamName}
                              onChange={(e) => setTeamName(e.target.value)}
                            />
                          </label>
                          <button disabled={participantBusy}>Créer</button>
                        </form>
                        <hr />
                        <form
                          onSubmit={(e) => {
                            e.preventDefault()
                            mutate(
                              async () =>
                                unwrapResult(
                                  await db!.rpc('join_team', {
                                    p_challenge: challengeId,
                                    p_code: teamCode
                                  })
                                ),
                              'Équipe rejointe.'
                            )
                          }}
                        >
                          <label>
                            Code d’invitation
                            <input
                              required
                              value={teamCode}
                              onChange={(e) => setTeamCode(e.target.value)}
                            />
                          </label>
                          <button disabled={participantBusy}>Rejoindre</button>
                        </form>
                      </>
                    ) : (
                      <p>Inscris-toi au challenge pour rejoindre une équipe.</p>
                    )}
                  </section>
                )}
                {tab === 'Barèmes' && dataReady && (
                  <section>
                    {refreshError && (
                      <p role="alert" className="admin-error">
                        {refreshError}{' '}
                        <button
                          type="button"
                          className="link"
                          onClick={() => run(() => refreshRankings(challengeId, true))}
                        >
                          Réessayer
                        </button>
                      </p>
                    )}
                    <h2 className="section-title section-title-blue">
                      <Glyph name="rules" />
                      Barèmes de l’édition
                    </h2>
                    {challenge.has_regulation && (
                      <EventRegulation
                        key={challenge.id}
                        id={challenge.id}
                        revision={dataRevision}
                      />
                    )}
                    <RuleTable rules={rules} />
                    <h3 className="intensity-title">Comment choisir l’intensité?</h3>
                    <div className="intensity-cards">
                      {['Intensité faible', 'Intensité modérée', 'Intensité élevée'].map(
                        (label, i) => (
                          <article key={label} className={'intensity-card intensity-' + i}>
                            <strong>{label}</strong>
                            <p>{intensityDescription(label)}</p>
                          </article>
                        )
                      )}
                    </div>
                    <p>
                      Utilise la catégorie spécifique du sport si elle existe, sans double
                      déclaration.
                    </p>
                    <p>
                      Les semaines commencent le lundi. Les points sont calculés selon les barèmes
                      configurés pour cette édition.
                    </p>
                    {bonusLoading && (
                      <p className="sub" role="status">
                        Chargement des bonus…
                      </p>
                    )}
                    {bonusError && (
                      <p className="admin-error" role="alert">
                        {bonusError}{' '}
                        <button
                          type="button"
                          className="link"
                          onClick={() => void refresh(challengeId, false, true).catch(() => {})}
                        >
                          Réessayer
                        </button>
                      </p>
                    )}
                    <BonusCatalog
                      automatic={automaticRules}
                      collective={viewReady ? collectiveOffers : []}
                      qr={viewReady ? qrOffers : []}
                      sports={rules}
                      groupPoints={bonusPoints}
                      groupMinimum={bonusMin}
                      groupLimit={bonusLimit}
                      today={today()}
                      closed={
                        !!challenge.archived ||
                        challenge.status === 'closed' ||
                        challenge.ends_on < today()
                      }
                      ready={viewReady}
                      loading={!viewReady && !refreshError}
                    />
                  </section>
                )}
              </>
            )}
          </>
        )}
      </main>
      <footer>
        <div className="footer-content">
          <span>ZeChallenge sportif · Version {__APP_VERSION__}</span>
          <span className="footer-separator" aria-hidden="true">
            ·
          </span>
          <button type="button" className="link" onClick={() => setPage('privacy')}>
            Confidentialité
          </button>
          <span className="footer-separator" aria-hidden="true">
            ·
          </span>
          <button type="button" className="link" onClick={openHelp}>
            Aide
          </button>
        </div>
      </footer>
    </div>
  )
}
createRoot(document.getElementById('root')!).render(<App />)

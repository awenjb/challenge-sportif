-- 070: final V0.9.0 consistency and feed pagination.
begin;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',5,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'submitted_at',a.submitted_at,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'reactions',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',r.challenge_id,'entry_id',r.entry_id,'reaction',r.reaction) order by r.challenge_id,r.entry_id),'[]'::jsonb) from public.feed_reactions r where r.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
create or replace function event_private.team_invitation_preview(p_challenge uuid,p_code text) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('challenge_id',c.id,'challenge_name',c.name,'team_id',t.id,'team_name',t.name,'motto',t.motto,
 'members',(select count(*) from public.memberships m where m.team_id=t.id and m.challenge_id=c.id),'max_team_size',c.max_team_size,
 'already_member',coalesce((select m.team_id=t.id from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()),false),
 'other_team',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid() and m.team_id is not null and m.team_id<>t.id),
 'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()))
 from public.teams t join public.challenges c on c.id=t.challenge_id
 where public.app_active() and t.challenge_id=p_challenge and t.invite_code=lower(btrim(p_code))
 and (c.registration_open or exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()))
 and c.status='published' and not c.archived and c.ends_on>=(now() at time zone 'America/Toronto')::date
$$;
create or replace function event_private.feed_reward_rows(p_challenge uuid,p_user uuid)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id,t.name team_name
  from public.memberships m left join public.teams t on t.id=m.team_id and t.challenge_id=m.challenge_id
  where m.challenge_id=p_challenge and m.user_id=p_user
 ), members as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name
  from own o join public.memberships m on m.challenge_id=p_challenge and (m.user_id=o.user_id or m.team_id=o.team_id)
  join public.profiles p on p.id=m.user_id
 ), auto_days as materialized (
  select b.*,r.criterion from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b
  join public.automatic_bonuses r on r.id=b.bonus_id
 ), bonus_rows as materialized (
  select b.id::text id,b.user_id,b.activity_date,e.title label,b.points,'qr'::text kind,b.claimed_at occurred_at,false collective
  from members m join public.bonus_claims b on b.challenge_id=p_challenge and b.user_id=m.user_id join public.bonus_events e on e.id=b.event_id
  union all
  select 'group-'||b.activity_date::text,b.user_id,b.activity_date,'Bonus de groupe',b.points,'group',null::timestamptz,false
  from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when o.team_id is null then p_user else null end,o.team_id) b
  union all
  select b.bonus_id::text||'-'||b.activity_date::text,b.user_id,b.activity_date,b.title,b.points,'automatic',null::timestamptz,b.criterion='team_points'
  from auto_days b
 ), honors as materialized (
  select * from public.success_awards_from_bonuses(p_challenge,p_user,true,
    (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b))
 ), entries(id,kind,user_id,team_id,actor,label,activity_date,occurred_at,quantity,unit,points,icon) as (
  select distinct 'team-bonus:'||o.team_id::text||':'||replace(b.id,'-'||b.activity_date::text,':'||b.activity_date::text),'team_bonus',null::uuid,o.team_id,o.team_name,b.label,b.activity_date,null::timestamptz,null::numeric,null::text,b.points,'team'
  from bonus_rows b cross join own o where b.collective and o.team_id is not null
  union all
  select 'collective-bonus:'||o.team_id::text||':'||a.bonus_id::text||':'||a.bucket::text,'collective_bonus',null::uuid,o.team_id,o.team_name,c.title,a.activity_date,null::timestamptz,null::numeric,null::text,a.points,'team'
  from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a join public.collective_bonuses c on c.id=a.bonus_id
  where o.team_id is not null and a.team_id=o.team_id and c.visible
  union all
  select 'honor:'||m.user_id::text||':'||h.id,'honor',m.user_id,null::uuid,m.name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h join members m on m.user_id=h.user_id where h.scope='personal'
  union all
  select 'team-honor:'||o.team_id::text||':'||h.id,'team_honor',null::uuid,o.team_id,o.team_name,h.label,h.activity_date,null::timestamptz,null::numeric,null::text,null::numeric,h.icon
  from honors h cross join own o where h.scope='team' and o.team_id is not null
 )
 select coalesce(jsonb_agg(to_jsonb(e) order by e.activity_date desc,e.id),'[]'::jsonb)
 from entries e where e.kind in ('honor','team_honor','team_bonus','collective_bonus')
$$;
-- The cursor compares the full activity entry identifier; match it in the index.
drop index if exists public.event_feed_activity_idx;
create index event_feed_activity_idx on public.activities(challenge_id,(coalesce(submitted_at,activity_date::timestamp at time zone 'America/Toronto')) desc,('activity:'||id::text) desc);
create or replace function public.event_feed_page(p_challenge uuid,p_filter text default 'all',p_before timestamptz default null,p_before_id text default null,p_limit integer default 12) returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare own_team uuid; uid uuid:=auth.uid(); n integer:=least(30,greatest(1,coalesce(p_limit,12)));
begin
 if p_filter is null or p_filter not in ('all','team','success') or (p_before is null)<>(p_before_id is null) then raise exception 'Filtre ou curseur invalide';end if;
 select m.team_id into own_team from public.memberships m join public.challenges c on c.id=m.challenge_id where m.challenge_id=p_challenge and m.user_id=uid and c.status<>'draft' and public.app_active();
 if not found then raise exception 'Accès à cet événement refusé' using errcode='42501';end if;
 return (
 with reps as materialized (
  select distinct on (m.team_id,case when m.team_id is null then m.user_id end) m.user_id from public.memberships m
  where m.challenge_id=p_challenge and (p_filter<>'team' or m.user_id=uid or (own_team is not null and m.team_id=own_team))
  and (exists(select 1 from public.event_successes s where s.challenge_id=p_challenge and s.enabled)
    or exists(select 1 from public.collective_bonuses b where b.challenge_id=p_challenge and b.enabled and b.visible)
    or exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.enabled and b.criterion='team_points' and (b.show_team_progress or m.team_id=own_team)))
  order by m.team_id,case when m.team_id is null then m.user_id end,m.user_id
 ), activity_rows as materialized (
  select 'activity:'||a.id::text id,coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto') sort_at,
    jsonb_build_object('id','activity:'||a.id::text,'kind','activity','user_id',a.user_id,'team_id',null,'actor',coalesce(m.display_name,p.display_name),
     'label',r.label,'activity_date',a.activity_date,'occurred_at',a.submitted_at,'quantity',a.quantity,'unit',r.unit,'points',null,'icon',null) item
  from public.activities a join public.memberships m on m.challenge_id=a.challenge_id and m.user_id=a.user_id
   join public.profiles p on p.id=a.user_id join public.rules r on r.id=a.rule_id and r.challenge_id=a.challenge_id
  where a.challenge_id=p_challenge and p_filter<>'success'
   and (p_filter<>'team' or m.user_id=uid or (own_team is not null and m.team_id=own_team))
   and (p_before is null or (coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto'),'activity:'||a.id::text)<(p_before,p_before_id))
  order by sort_at desc,id desc limit n+1
 ), reward_rows as (
  select e.item->>'id' id,(e.item->>'activity_date')::date::timestamp at time zone 'America/Toronto' sort_at,e.item
  from reps r cross join lateral jsonb_array_elements(event_private.feed_reward_rows(p_challenge,r.user_id)) e(item)
  where e.item->>'kind'<>'team_bonus' or (e.item->>'team_id')::uuid=own_team or exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.id::text=left(split_part(e.item->>'id',':',3),36) and b.show_team_progress)
 ), candidates as (
  select * from activity_rows union all select * from reward_rows r where p_before is null or (r.sort_at,r.id)<(p_before,p_before_id)
 ), page as materialized (select * from candidates order by sort_at desc,id desc limit n+1),
 shown as materialized (select * from page order by sort_at desc,id desc limit n)
 select jsonb_build_object('rows',event_private.decorate_feed(p_challenge,(select coalesce(jsonb_agg(s.item order by s.sort_at desc,s.id desc),'[]'::jsonb) from shown s),uid),
  'next',case when (select count(*) from page)>n then (select jsonb_build_object('at',s.sort_at,'id',s.id) from shown s order by s.sort_at,s.id limit 1) else null end)
 );
end$$;
create or replace function public.set_feed_reaction(p_challenge uuid,p_entry text,p_reaction text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); aid uuid; actor_id uuid; rep_id uuid; kind text:=split_part(p_entry,':',1); result jsonb;
begin
 if not public.app_active() or not exists(select 1 from public.memberships m join public.challenges c on c.id=m.challenge_id where m.challenge_id=p_challenge and m.user_id=uid and c.status<>'draft' and not c.archived) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_entry is null or length(p_entry)>200 or (p_reaction is not null and p_reaction not in ('flame','clap','strength')) then raise exception 'Réaction invalide';end if;
 if kind='activity' then
  if p_entry !~ '^activity:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Actualité invalide';end if;
  aid:=split_part(p_entry,':',2)::uuid;
  perform 1 from public.activities a where a.id=aid and a.challenge_id=p_challenge for share;
  if not found then raise exception 'Actualité introuvable';end if;
 elsif kind in ('honor','team-honor','team-bonus','collective-bonus') then
  if split_part(p_entry,':',2) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Actualité invalide';end if;
  actor_id:=split_part(p_entry,':',2)::uuid;
  if kind='team-bonus' and not exists(select 1 from public.memberships m where m.challenge_id=p_challenge and m.user_id=uid and m.team_id=actor_id) and not exists(select 1 from public.automatic_bonuses b where b.challenge_id=p_challenge and b.id::text=left(split_part(p_entry,':',3),36) and b.show_team_progress) then raise exception 'Actualité introuvable';end if;
  select m.user_id into rep_id from public.memberships m where m.challenge_id=p_challenge and ((kind='honor' and m.user_id=actor_id) or (kind<>'honor' and m.team_id=actor_id)) order by m.user_id limit 1;
  if rep_id is null or not exists(select 1 from jsonb_array_elements(event_private.feed_reward_rows(p_challenge,rep_id)) e where e->>'id'=p_entry) then raise exception 'Actualité introuvable';end if;
 else raise exception 'Actualité invalide';end if;
 if p_reaction is null then delete from public.feed_reactions where challenge_id=p_challenge and user_id=uid and entry_id=p_entry;
 else insert into public.feed_reactions(challenge_id,user_id,entry_id,activity_id,reaction) values(p_challenge,uid,p_entry,aid,p_reaction)
 on conflict(challenge_id,user_id,entry_id) do update set reaction=excluded.reaction;end if;
 select jsonb_build_object('flame',count(*) filter(where r.reaction='flame'),'clap',count(*) filter(where r.reaction='clap'),
  'strength',count(*) filter(where r.reaction='strength'),'mine',max(r.reaction) filter(where r.user_id=uid)) into result
 from public.feed_reactions r where r.challenge_id=p_challenge and r.entry_id=p_entry;
 return result;
end$$;
notify pgrst,'reload schema';
commit;

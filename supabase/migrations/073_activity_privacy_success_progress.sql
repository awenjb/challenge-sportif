-- 073: account-wide activity visibility and success progress.
begin;
alter table public.profiles add column if not exists activity_visibility text not null default 'all' check(activity_visibility in ('all','team','private'));
create or replace function event_private.can_view_activity(p_challenge uuid,p_user uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.app_active() and exists (
 select 1 from public.memberships t join public.profiles p on p.id=t.user_id
 left join public.memberships v on v.challenge_id=t.challenge_id and v.user_id=auth.uid()
 where t.challenge_id=p_challenge and t.user_id=p_user
 and (t.user_id=auth.uid() or public.can_manage_event(p_challenge) or (v.user_id is not null and (p.activity_visibility='all' or (p.activity_visibility='team' and t.team_id is not null and t.team_id=v.team_id)))))
$$;
revoke all on function event_private.can_view_activity(uuid,uuid) from public,anon,authenticated;
create or replace function public.set_my_activity_visibility(p_visibility text) returns text
language plpgsql security definer set search_path='' as $$
begin
 if not public.app_active() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_visibility is null or p_visibility not in ('all','team','private') then raise exception 'Visibilité invalide';end if;
 update public.profiles set activity_visibility=p_visibility where id=auth.uid();
 if not found then raise exception 'Profil introuvable';end if;
 return p_visibility;
end$$;
revoke all on function public.set_my_activity_visibility(text) from public,anon,authenticated;
grant execute on function public.set_my_activity_visibility(text) to authenticated;
create or replace function event_private.success_progress(p_challenge uuid,p_user uuid,p_include_peers boolean default true,p_bonus_rows jsonb default null)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with own as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.user_id=p_user
 ), config as materialized (
  select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and s.criterion<>'success_count' and (s.scope='personal' or o.team_id is not null)
 ), members as materialized (
  select m.user_id from public.memberships m cross join own o
  where m.challenge_id=p_challenge and (m.user_id=o.user_id or (m.team_id=o.team_id and (p_include_peers or exists(select 1 from config where scope='team'))))
 ), acts as materialized (
  select a.id,a.user_id,a.rule_id,a.activity_date,a.quantity,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and exists(select 1 from config)
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('quota_count','sport_points')) group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
   public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where (s.full_rate_limit is not null and s.cumulative_q>=s.full_rate_limit) or (s.weekly_points_cap is not null and s.pts>=s.weekly_points_cap)
  group by s.user_id,s.rule_id,s.wk
 ), bonus_rows as materialized (
  select b.user_id,b.activity_date from jsonb_to_recordset(coalesce(p_bonus_rows,'[]'::jsonb)) b(user_id uuid,activity_date date)
  join members m on m.user_id=b.user_id where exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from public.bonus_claims b join members m on m.user_id=b.user_id where p_bonus_rows is null and b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_group_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
  union all
  select b.user_id,b.activity_date from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) and o.team_id is not null then null else p_user end,case when (p_include_peers or exists(select 1 from config where scope='team' and criterion='bonus_count')) then o.team_id else null end) b
  where p_bonus_rows is null and exists(select 1 from config where criterion='bonus_count')
 ), signals as (
  select c.id,a.user_id,a.activity_date,a.rule_id,
   case when c.criterion='activity' and c.rule_id is not null then a.quantity else 1::numeric end amount
  from config c join acts a on (c.rule_id is null or c.rule_id=a.rule_id)
  where c.criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak')
  union all select c.id,s.user_id,s.activity_date,s.rule_id,s.pts-s.before_pts from config c cross join sport s where c.criterion='sport_points'
  union all select c.id,q.user_id,q.activity_date,q.rule_id,1::numeric from config c cross join quota_dates q where c.criterion='quota_count'
  union all select c.id,b.user_id,b.activity_date,null::uuid,1::numeric from config c cross join bonus_rows b where c.criterion='bonus_count'
 ), eligible as (
  select s.*,c.criterion,c.threshold,c.frequency,
   case when c.criterion='weekly_days' or c.frequency='weekly' then date_trunc('week',s.activity_date::timestamp)::date when c.frequency='daily' then s.activity_date else c.starts_on end bucket
  from signals s join config c on c.id=s.id
  where s.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from s.activity_date)::smallint=any(c.weekdays)
    and (c.scope='team' or p_include_peers or s.user_id=p_user)
 ), increments as (
  select id,user_id,bucket,activity_date,sum(amount) amount from eligible where criterion not in ('diversity','weekly_days','streak') group by 1,2,3,4
  union all select id,user_id,bucket,min(activity_date),1::numeric from eligible where criterion='diversity' group by id,user_id,bucket,rule_id
  union all select distinct id,user_id,bucket,activity_date,1::numeric from eligible where criterion='weekly_days'
 ), by_day as (
  select id,user_id,bucket,activity_date,sum(amount) amount from increments group by 1,2,3,4
 ), cumulative as (
  select d.*,sum(amount) over(partition by id,user_id,bucket order by activity_date rows unbounded preceding) total from by_day d
 ), streak_days as (
  select d.*,activity_date-(row_number() over(partition by id,user_id,bucket order by activity_date))::int island
  from (select distinct id,user_id,bucket,activity_date from eligible where criterion='streak') d
 ), streak_runs as (
  select d.*,row_number() over(partition by id,user_id,bucket,island order by activity_date) total from streak_days d

 ), base_amounts as (
 select id,user_id,bucket,max(total)::numeric amount from (
  select id,user_id,bucket,total from cumulative union all select id,user_id,bucket,total from streak_runs
 ) q group by id,user_id,bucket
 ), collector_config as (
 select s.* from public.event_successes s cross join own o where s.challenge_id=p_challenge and s.enabled and s.criterion='success_count' and (s.scope='personal' or o.team_id is not null)
 ), base_awards as materialized (
 select * from public.base_success_awards_from_bonuses(p_challenge,p_user,true,null)
 ), owned_awards as (
 select a.user_id,left(a.id,36) definition_id,a.activity_date from base_awards a where a.scope='personal'
 union all select m.user_id,left(a.id,36),a.activity_date from base_awards a cross join members m where a.scope='team'
 ), collector_amounts as (
 select c.id,a.user_id,case when c.frequency='weekly' then date_trunc('week',a.activity_date::timestamp)::date when c.frequency='daily' then a.activity_date else c.starts_on end bucket,count(distinct a.definition_id)::numeric amount
 from collector_config c join owned_awards a on a.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
 and extract(isodow from a.activity_date)::smallint=any(c.weekdays)
 group by 1,2,3
 ), amounts as (select * from base_amounts union all select * from collector_amounts),
 definitions as (select * from config union all select * from collector_config),
 personal as (
 select d.id,coalesce(max(a.amount),0) value,d.threshold target,'criterion'::text kind
 from definitions d left join amounts a on a.id=d.id and a.user_id=p_user
 where d.scope='personal' group by d.id,d.threshold
 ), team_buckets as (
 select a.id,a.bucket,count(*) filter(where a.amount>=d.threshold)::numeric value
 from amounts a join definitions d on d.id=a.id where d.scope='team' group by a.id,a.bucket
 ), team as (
 select d.id,coalesce(max(b.value),0) value,greatest(2,(select count(*) from members))::numeric target,'members'::text kind
 from definitions d left join team_buckets b on b.id=d.id where d.scope='team' and d.criterion<>'team_size' group by d.id
 ), team_size as (
 select d.id,(select count(*)::numeric from public.memberships m where m.challenge_id=p_challenge and m.team_id=o.team_id and m.team_joined_on<=eligible.last_day) value,d.threshold target,'members'::text kind
 from definitions d cross join own o cross join lateral (select max(least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n) last_day from generate_series(0,6) g(n) where least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n>=d.starts_on and extract(isodow from least(d.ends_on,(now() at time zone 'America/Toronto')::date)-g.n)::smallint=any(d.weekdays)) eligible
 where d.criterion='team_size'
 ), result as (select * from personal union all select * from team union all select * from team_size)
 select coalesce(jsonb_object_agg(id::text,jsonb_build_object('value',least(value,target),'target',target,'kind',kind)),'{}'::jsonb) from result
$$;
revoke all on function event_private.success_progress(uuid,uuid,boolean,jsonb) from public,anon,authenticated;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare j jsonb; visible boolean; honors jsonb; catalog jsonb;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 j:=event_private.participant_profile(p_challenge,p_user,p_week,p_offset);
 if j is null then return null;end if;
 visible:=event_private.can_view_activity(p_challenge,p_user);
 select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.label,h.id),'[]'::jsonb) into honors
 from public.success_awards_for_view(p_challenge,p_user,false) h where h.user_id=p_user or h.scope='team';
 select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) into catalog
 from public.event_successes s where s.challenge_id=p_challenge and s.enabled and (p_user=auth.uid() or exists(select 1 from jsonb_array_elements(honors) h where left(h->>'id',36)=s.id::text));
 j:=j||jsonb_build_object('can_view_activities',visible,'honors',honors,'success_catalog',catalog);
 if not visible then
  j:=j||jsonb_build_object('rows','[]'::jsonb,'total',0,'history_version',null,'can_view_statistics',false,'statistics',null,'quota_count',null,'favorite_activity',null,'best_friend',null,'bonus_rows','[]'::jsonb,'bonus_total',null);
 end if;
 if p_user<>auth.uid() then j:=j||jsonb_build_object('best_friend',null);end if;
 if p_user=auth.uid() then
  j:=j||jsonb_build_object('activity_visibility',(select p.activity_visibility from public.profiles p where p.id=p_user),'success_progress',case when coalesce(p_offset,0)<=0 then event_private.success_progress(p_challenge,p_user) else null end);
 end if;
 return j;
end$$;
create or replace function public.scoped_activity_feed(p_challenge uuid,p_user uuid)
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
 ), entries as (
  select 'activity:'||a.id::text id,'activity'::text kind,m.user_id,null::uuid team_id,m.name actor,r.label,
   a.activity_date,a.submitted_at occurred_at,a.quantity,r.unit,null::numeric points,null::text icon
  from members m cross join lateral (
   select a.id,a.rule_id,a.activity_date,a.submitted_at,a.quantity from public.activities a
   where a.challenge_id=p_challenge and a.user_id=m.user_id
   and event_private.can_view_activity(p_challenge,a.user_id)
   order by coalesce(a.submitted_at,a.activity_date::timestamp at time zone 'America/Toronto') desc,a.id limit 6
  ) a join public.rules r on r.id=a.rule_id
  union all
  select case b.kind when 'qr' then 'qr:'||b.id when 'group' then 'group:'||m.user_id::text||':'||b.activity_date::text else 'auto:'||m.user_id::text||':'||replace(b.id,'-'||b.activity_date::text,':'||b.activity_date::text) end,
    'bonus',m.user_id,null::uuid,m.name,b.label,b.activity_date,b.occurred_at,null::numeric,null::text,b.points,case when b.kind='group' then 'team' else 'bolt' end
  from bonus_rows b join members m on m.user_id=b.user_id where not b.collective
  union all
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
 ), candidates as materialized (
  -- Date-only entries retain their known day and no fictional timestamp.
  select e.*,coalesce(e.occurred_at,e.activity_date::timestamp at time zone 'America/Toronto') sort_at,
   case e.kind when 'team_honor' then 0 when 'collective_bonus' then 1 when 'team_bonus' then 2 when 'honor' then 3 else 4 end sort_kind
  from entries e
 ), latest_activities as (
  select e.* from candidates e where e.kind='activity'
  order by e.sort_at desc,e.sort_kind,e.id limit 6
 ), latest_rewards as (
  select e.* from candidates e where e.kind in ('honor','team_honor','team_bonus','collective_bonus')
  order by e.sort_at desc,e.sort_kind,e.id limit 2
 ), ordered as (
  select * from latest_activities union all select * from latest_rewards
 )
 select jsonb_build_object(
  'bonus_total',(select coalesce(sum(b.points),0) from bonus_rows b where b.user_id=p_user),
  'recent_successes',coalesce((select jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id) from
    (select id,activity_date,label,points,kind from bonus_rows where user_id=p_user order by activity_date desc,kind,id limit 3) b),'[]'::jsonb),
  'entries',coalesce((select jsonb_agg(to_jsonb(e)-'sort_at'-'sort_kind' order by e.sort_at desc,e.sort_kind,e.id) from ordered e),'[]'::jsonb),
  'honors',coalesce((select jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.label,h.id) from
   (select * from honors where user_id=p_user or scope='team' order by activity_date desc,label,id limit 3) h),'[]'::jsonb)
 )
$$;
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
  where a.challenge_id=p_challenge and p_filter<>'success' and event_private.can_view_activity(p_challenge,a.user_id)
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
  perform 1 from public.activities a where a.id=aid and a.challenge_id=p_challenge and event_private.can_view_activity(p_challenge,a.user_id) for share;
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
-- Remove individual sport breakdowns and dated bonus details from teammate views.
create or replace function public.my_team_details(p_challenge uuid,p_week date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare j jsonb;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 j:=event_private.my_team_details(p_challenge,p_week);
 if j is null then return null;end if;
 j:=jsonb_set(j,'{members}',(select coalesce(jsonb_agg(case when event_private.can_view_activity(p_challenge,(m->>'id')::uuid) then m else m||jsonb_build_object('activities','[]'::jsonb,'bonus_rows','[]'::jsonb,'group_bonus',0,'qr_bonus',0,'automatic_bonus',0,'activity_hidden',true) end order by ord),'[]'::jsonb) from jsonb_array_elements(j->'members') with ordinality a(m,ord)));
 if jsonb_typeof(j->'bonus_progress')='array' then
  j:=jsonb_set(j,'{bonus_progress}',(select coalesce(jsonb_agg(b||jsonb_build_object(
   'reached_count',(select count(*) from jsonb_array_elements(b->'members') m where (m->>'points')::numeric>=(b->>'threshold')::numeric),
   'all_earned',(select count(*)>=2 and coalesce(bool_and((m->>'earned')::boolean),false) from jsonb_array_elements(b->'members') m),
   'all_earned_before',(select count(*)>=2 and coalesce(bool_and((m->>'earned_before')::boolean),false) from jsonb_array_elements(b->'members') m),
   'members',(select coalesce(jsonb_agg(case when event_private.can_view_activity(p_challenge,(m->>'id')::uuid) then m else m||jsonb_build_object('points',null,'earned',null,'earned_before',null,'activity_hidden',true) end order by mo),'[]'::jsonb) from jsonb_array_elements(b->'members') with ordinality z(m,mo))
  ) order by bo),'[]'::jsonb) from jsonb_array_elements(j->'bonus_progress') with ordinality y(b,bo)));
 end if;
 if jsonb_typeof(j->'collective_bonuses')='array' then
  j:=jsonb_set(j,'{collective_bonuses}',(select coalesce(jsonb_agg(b||jsonb_build_object(
   'achieved_count',(select count(*) from jsonb_array_elements(b->'members') m where (m->>'complete')::boolean),
   'members',(select coalesce(jsonb_agg(case when event_private.can_view_activity(p_challenge,(m->>'id')::uuid) then m else m||jsonb_build_object('progress',null,'complete',null,'activity_hidden',true) end order by mo),'[]'::jsonb) from jsonb_array_elements(b->'members') with ordinality z(m,mo))
  ) order by bo),'[]'::jsonb) from jsonb_array_elements(j->'collective_bonuses') with ordinality y(b,bo)));
 end if;
 return j;
end$$;
create or replace function public.my_team_timeline(p_challenge uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare j jsonb;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 j:=event_private.my_team_timeline(p_challenge);
 if j is null then return null;end if;
 return jsonb_set(j,'{members}',(select coalesce(jsonb_agg(m order by ord),'[]'::jsonb) from jsonb_array_elements(j->'members') with ordinality a(m,ord) where event_private.can_view_activity(p_challenge,(m->>'id')::uuid)));
end$$;
revoke all on function public.scoped_activity_feed(uuid,uuid) from public,anon,authenticated;
revoke all on function public.participant_profile(uuid,uuid,date,integer),public.my_team_details(uuid,date),public.my_team_timeline(uuid),public.event_feed_page(uuid,text,timestamptz,text,integer),public.set_feed_reaction(uuid,text,text) from public,anon,authenticated;
grant execute on function public.participant_profile(uuid,uuid,date,integer),public.my_team_details(uuid,date),public.my_team_timeline(uuid),public.event_feed_page(uuid,text,timestamptz,text,integer),public.set_feed_reaction(uuid,text,text) to authenticated;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',5,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended,'activity_visibility',p.activity_visibility),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'submitted_at',a.submitted_at,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'reactions',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',r.challenge_id,'entry_id',r.entry_id,'reaction',r.reaction) order by r.challenge_id,r.entry_id),'[]'::jsonb) from public.feed_reactions r where r.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
notify pgrst,'reload schema';
commit;

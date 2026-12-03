-- 057: strictly six latest activities and two latest successes/challenges.
begin;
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
  where o.team_id is not null and a.team_id=o.team_id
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
revoke execute on function public.scoped_activity_feed(uuid,uuid) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;

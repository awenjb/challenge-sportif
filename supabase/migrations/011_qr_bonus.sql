-- 011: one-time QR bonus activities, per edition and participant.
begin;
create table public.bonus_events(
 id uuid primary key default gen_random_uuid(),challenge_id uuid not null references public.challenges on delete cascade,
 token uuid not null unique default gen_random_uuid(),title text not null check(length(btrim(title)) between 1 and 100),
 description text not null default '' check(length(description)<=2000),points numeric not null check(points>0 and points<=1000),
 starts_on date not null,ends_on date not null check(ends_on>=starts_on),enabled boolean not null default true,
 created_at timestamptz not null default now(),unique(id,challenge_id)
);
create table public.bonus_claims(
 id uuid primary key default gen_random_uuid(),event_id uuid not null,challenge_id uuid not null,user_id uuid not null,
 activity_date date not null,points numeric not null check(points>0),claimed_at timestamptz not null default now(),
 unique(event_id,user_id),foreign key(event_id,challenge_id) references public.bonus_events(id,challenge_id) on delete cascade,
 foreign key(challenge_id,user_id) references public.memberships(challenge_id,user_id) on delete cascade
);
create index bonus_claims_challenge_user_date on public.bonus_claims(challenge_id,user_id,activity_date);
alter table public.bonus_events enable row level security;
alter table public.bonus_claims enable row level security;
revoke all on public.bonus_events,public.bonus_claims from public,anon,authenticated;
create function public.admin_create_bonus(p_challenge uuid,p_title text,p_description text,p_points numeric,p_start date,p_end date) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 insert into public.bonus_events(challenge_id,title,description,points,starts_on,ends_on) values(p_challenge,btrim(p_title),coalesce(p_description,''),p_points,p_start,p_end) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'title',p_title,'points',p_points));
 return new_id;
end$$;
create function public.admin_bonus_list(p_challenge uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('claim_count',(select count(*) from public.bonus_claims b where b.event_id=e.id)) order by e.created_at desc),'[]'::jsonb) from public.bonus_events e where e.challenge_id=p_challenge);
end$$;
create function public.admin_set_bonus_enabled(p_event uuid,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 update public.bonus_events e set enabled=p_enabled where e.id=p_event and exists(select 1 from public.challenges c where c.id=e.challenge_id and not c.archived and c.status in ('draft','published'));
 if not found then raise exception 'Bonus ou édition non modifiable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_bonus_enabled',p_event::text,jsonb_build_object('enabled',p_enabled));
end$$;
create function public.inspect_bonus(p_token uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('title',e.title,'description',e.description,'points',e.points,'challenge_id',c.id,'challenge_name',c.name,'starts_on',e.starts_on,'ends_on',e.ends_on,
 'claimed',exists(select 1 from public.bonus_claims b where b.event_id=e.id and b.user_id=auth.uid()),
 'eligible',e.enabled and (now() at time zone 'America/Toronto')::date between e.starts_on and e.ends_on and public.can_log(c.id,(now() at time zone 'America/Toronto')::date))
 from public.bonus_events e join public.challenges c on c.id=e.challenge_id where e.token=p_token and public.app_active() and c.status<>'draft'
$$;
create function public.claim_bonus(p_token uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare e public.bonus_events%rowtype;d date:=(now() at time zone 'America/Toronto')::date;new_id uuid;
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 select * into e from public.bonus_events where token=p_token for share;
 if not found then raise exception 'Bonus introuvable';end if;
 if exists(select 1 from public.bonus_claims b where b.event_id=e.id and b.user_id=auth.uid()) then raise exception 'Ce bonus a déjà été ajouté à ton profil';end if;
 if not e.enabled or d not between e.starts_on and e.ends_on or not public.can_log(e.challenge_id,d) then raise exception 'Bonus indisponible ou inscription à cette édition requise';end if;
 insert into public.bonus_claims(event_id,challenge_id,user_id,activity_date,points) values(e.id,e.challenge_id,auth.uid(),d,e.points) on conflict(event_id,user_id) do nothing returning id into new_id;
 if new_id is null then raise exception 'Ce bonus a déjà été ajouté à ton profil';end if;
 return jsonb_build_object('challenge_id',e.challenge_id,'title',e.title,'points',e.points);
end$$;
create function public.my_bonus_activities(p_challenge uuid) returns table(id uuid,activity_date date,title text,points numeric) language sql stable security definer set search_path='' as $$
 select b.id,b.activity_date,e.title,b.points from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join public.challenges c on c.id=b.challenge_id
 where b.challenge_id=p_challenge and b.user_id=auth.uid() and public.app_active() and (c.status<>'draft' or public.is_admin()) order by b.activity_date desc,b.id
$$;
create or replace function public.score_members(p_challenge uuid,p_week date) returns table(user_id uuid,team_id uuid,points numeric,weekly_points numeric)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q from public.activities a where a.challenge_id=p_challenge group by 1,2,3
 ),scores as (
 select q.user_id,q.wk,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts from quantities q join public.rules r on r.id=q.rule_id
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.group_bonus_days(p_challenge) b
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.bonus_claims b where b.challenge_id=p_challenge
 )
 select m.user_id,m.team_id,coalesce(sum(s.pts),0),coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
$$;
create or replace function public.my_team_timeline(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.starts_on,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as last_day
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select m.user_id,p.display_name from public.memberships m join own o on o.team_id=m.team_id join public.profiles p on p.id=m.user_id
  where m.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
  from public.activities a join members m on m.user_id=a.user_id cross join own o
  where a.challenge_id=p_challenge and a.activity_date between o.starts_on and o.last_day group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), scores as (
  select q.user_id,q.rule_id,q.wk,q.activity_date,public.compute_rule_points(q.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts
  from running q join public.rules r on r.id=q.rule_id
 ), increments as (
  select user_id,activity_date,pts-lag(pts,1,0::numeric) over(partition by user_id,rule_id,wk order by activity_date) delta from scores
 ), daily_delta as (
  select user_id,activity_date,sum(delta) delta from (select * from increments union all select b.user_id,b.activity_date,b.points from public.group_bonus_days(p_challenge) b join members m on m.user_id=b.user_id cross join own o where b.activity_date between o.starts_on and o.last_day union all select b.user_id,b.activity_date,b.points from public.bonus_claims b join members m on m.user_id=b.user_id cross join own o where b.challenge_id=p_challenge and b.activity_date between o.starts_on and o.last_day) d group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
create or replace function public.my_team_details(p_challenge uuid,p_week date) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.team_scoring,c.max_team_size from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select s.user_id,p.display_name,s.points,s.weekly_points
  from public.score_members(p_challenge,p_week) s join own o on o.team_id=s.team_id join public.profiles p on p.id=s.user_id
 ), quantities as (
  select a.user_id,a.rule_id,sum(a.quantity) quantity
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date
  group by a.user_id,a.rule_id
 ), breakdown as (
  select q.user_id,q.rule_id,r.label,r.unit,q.quantity,public.compute_rule_points(q.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from quantities q join public.rules r on r.id=q.rule_id
 )
 select jsonb_build_object('team_id',o.team_id,'mode',o.team_scoring,'max_team_size',o.max_team_size,
 'points',coalesce((select case when o.team_scoring='average' then avg(m.points) else sum(m.points) end from members m),0),
 'weekly_points',coalesce((select case when o.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end from members m),0),
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'weekly_points',m.weekly_points,'group_bonus',coalesce((select sum(b.points) from public.group_bonus_days(p_challenge) b where b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'qr_bonus',coalesce((select sum(b.points) from public.bonus_claims b where b.challenge_id=p_challenge and b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'activities',(select coalesce(jsonb_agg(jsonb_build_object('rule_id',b.rule_id,'label',b.label,'unit',b.unit,'quantity',b.quantity,'points',b.points) order by b.points desc,b.label),'[]'::jsonb) from breakdown b where b.user_id=m.user_id)) order by m.weekly_points desc,m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), all_rows as (
 select a.id,a.activity_date,r.label,r.unit,a.quantity,cardinality(a.group_member_ids)>0 as is_group,false as is_bonus
 from public.activities a join public.rules r on r.id=a.rule_id join allowed x on x.user_id=a.user_id
 where a.challenge_id=p_challenge
 union all select b.id,b.activity_date,e.title,'pts',b.points,false,true from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join allowed x on x.user_id=b.user_id where b.challenge_id=p_challenge
 ), rows as (select * from all_rows order by activity_date desc,id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'team',x.team_name,'points',s.points,'weekly_points',s.weekly_points,
 'total',(select count(*) from all_rows),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r))
 from allowed x join public.score_members(p_challenge,p_week) s on s.user_id=x.user_id
$$;
create or replace function public.leaderboard_details(p_challenge uuid,p_week date,p_teams boolean) returns table(id uuid,name text,points numeric,weekly_points numeric,activity_count bigint,weekly_activity_count bigint) language sql stable security definer set search_path='' as $$
 with allowed as (
 select c.id,c.team_scoring from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.is_admin())
 ), totals as (
 select s.* from allowed c cross join lateral public.score_members(c.id,p_week) s
 ), counts as (
 select a.user_id,count(*) n,count(*) filter(where date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date) wn
 from (select user_id,challenge_id,activity_date from public.activities union all select user_id,challenge_id,activity_date from public.bonus_claims) a join allowed c on c.id=a.challenge_id group by a.user_id
 ), ranked as (
 select t.user_id rid,p.display_name n,t.points pts,t.weekly_points wp,coalesce(a.n,0) ac,coalesce(a.wn,0) wac from totals t join public.profiles p on p.id=t.user_id left join counts a on a.user_id=t.user_id where not p_teams
 union all
 select tm.id,tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end,coalesce(sum(a.n),0)::bigint,coalesce(sum(a.wn),0)::bigint
 from totals t join public.teams tm on tm.id=t.team_id join allowed c on c.id=tm.challenge_id left join counts a on a.user_id=t.user_id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select rid,n,pts,wp,ac,wac from ranked order by pts desc,n,rid
$$;
revoke execute on function public.admin_create_bonus(uuid,text,text,numeric,date,date),public.admin_bonus_list(uuid),public.admin_set_bonus_enabled(uuid,boolean),public.inspect_bonus(uuid),public.claim_bonus(uuid),public.my_bonus_activities(uuid) from public,anon,authenticated;
grant execute on function public.admin_create_bonus(uuid,text,text,numeric,date,date),public.admin_bonus_list(uuid),public.admin_set_bonus_enabled(uuid,boolean),public.inspect_bonus(uuid),public.claim_bonus(uuid),public.my_bonus_activities(uuid) to authenticated;
notify pgrst,'reload schema';
commit;

-- 081: freeze the first ranking of the Toronto civil day before any scoring write.
begin;
create table if not exists event_private.daily_rank_reference(
 challenge_id uuid primary key references public.challenges(id) on delete cascade,
 reference_date date not null,
 individual jsonb not null,
 teams jsonb not null
);
alter table event_private.daily_rank_reference enable row level security;
revoke all on event_private.daily_rank_reference from public,anon,authenticated;

create or replace function event_private.ensure_daily_rank_reference(p_challenge uuid)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare d date:=(now() at time zone 'America/Toronto')::date; wk date:=date_trunc('week',d::timestamp)::date; mode text; result jsonb; members_json jsonb;
begin
 select c.team_scoring into mode from public.challenges c where c.id=p_challenge and c.status='published' and not c.archived and d between c.starts_on and c.ends_on;
 if not found then return null;end if;
 select jsonb_build_object('individual',r.individual,'teams',r.teams) into result from event_private.daily_rank_reference r where r.challenge_id=p_challenge and r.reference_date=d;
 if found then return result;end if;
 -- Use the same transaction lock as the lazy scoring cache, so concurrent first visits/writes share one baseline.
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-ranking:'||p_challenge::text,0));
 select jsonb_build_object('individual',r.individual,'teams',r.teams) into result from event_private.daily_rank_reference r where r.challenge_id=p_challenge and r.reference_date=d;
 if found then return result;end if;
 members_json:=public.cached_ranking_members(p_challenge,wk);
 with members as (
  select * from jsonb_to_recordset(members_json) m(id uuid,team_id uuid,points numeric,weekly_points numeric)
 ), individuals as (
  select m.id,coalesce(e.display_name,p.display_name) name,m.points,m.weekly_points from members m join public.memberships e on e.challenge_id=p_challenge and e.user_id=m.id join public.profiles p on p.id=m.id
 ), collective as materialized (select * from public.collective_bonus_totals(p_challenge,wk,null)), teams as (
  select t.id,t.name,(case when mode='average' then avg(m.points) else sum(m.points) end)+coalesce(max(b.points),0) points,
   (case when mode='average' then avg(m.weekly_points) else sum(m.weekly_points) end)+coalesce(max(b.weekly_points),0) weekly_points
  from members m join public.teams t on t.id=m.team_id and t.challenge_id=p_challenge left join collective b on b.team_id=t.id group by t.id,t.name
 ), all_rows as (
  select 'individual' category,* from individuals union all select 'teams',* from teams
 ), positions as (
  select category,id,row_number() over(partition by category order by points desc,name,id) total_rank,row_number() over(partition by category order by weekly_points desc,name,id) weekly_rank from all_rows
 )
 select jsonb_build_object('individual',coalesce(jsonb_object_agg(id::text,jsonb_build_object('total',total_rank,'week',weekly_rank)) filter(where category='individual'),'{}'::jsonb),
 'teams',coalesce(jsonb_object_agg(id::text,jsonb_build_object('total',total_rank,'week',weekly_rank)) filter(where category='teams'),'{}'::jsonb)) into result from positions;
 insert into event_private.daily_rank_reference(challenge_id,reference_date,individual,teams) values(p_challenge,d,result->'individual',result->'teams')
 on conflict(challenge_id) do update set reference_date=excluded.reference_date,individual=excluded.individual,teams=excluded.teams;
 return result;
end$$;

create or replace function event_private.capture_daily_rank_before_write() returns trigger
language plpgsql volatile security definer set search_path='' as $$
declare cid uuid; previous_id uuid;
begin
 if tg_table_name='challenges' then
  perform event_private.ensure_daily_rank_reference(old.id);
 elsif tg_table_name='profiles' then
  for cid in select m.challenge_id from public.memberships m where m.user_id=old.id order by m.challenge_id loop
   perform event_private.ensure_daily_rank_reference(cid);
  end loop;
 else
  if tg_op<>'INSERT' then previous_id:=old.challenge_id;end if;
  if tg_op<>'DELETE' then cid:=new.challenge_id;end if;
  if previous_id is not null and cid is not null and previous_id<>cid then
   perform event_private.ensure_daily_rank_reference(least(previous_id,cid));
   perform event_private.ensure_daily_rank_reference(greatest(previous_id,cid));
  else
   perform event_private.ensure_daily_rank_reference(coalesce(cid,previous_id));
  end if;
 end if;
 if tg_op='DELETE' then return old;end if;return new;
end$$;
do $$
declare tbl text;
begin
 foreach tbl in array array['activities','memberships','rules','bonus_claims','automatic_bonuses','collective_bonuses','teams','bonus_events'] loop
  execute format('drop trigger if exists daily_rank_before_write on public.%I',tbl);
  execute format('create trigger daily_rank_before_write before insert or update or delete on public.%I for each row execute function event_private.capture_daily_rank_before_write()',tbl);
 end loop;
end$$;
drop trigger if exists daily_rank_before_write on public.challenges;
create trigger daily_rank_before_write before update of team_scoring,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit,starts_on,ends_on,status,archived on public.challenges for each row execute function event_private.capture_daily_rank_before_write();
drop trigger if exists daily_rank_before_write on public.profiles;
create trigger daily_rank_before_write before update of display_name on public.profiles for each row when(old.display_name is distinct from new.display_name) execute function event_private.capture_daily_rank_before_write();

-- Reuse the authoritative current rankings and replace only the rank-delta fields.
create or replace function public.ranking_bundle(p_challenge uuid,p_week date) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare baseline jsonb; j jsonb; category text; d date:=(now() at time zone 'America/Toronto')::date; wk date:=date_trunc('week',p_week::timestamp)::date; weekly boolean;
begin
 if exists(select 1 from public.challenges c where c.id=p_challenge and (c.access_mode='private' or not c.listed or not c.outsider_preview)) and not public.event_can_read(p_challenge) then raise exception 'Accès à cet événement refusé' using errcode='42501';end if;
 if not public.app_active() then return null;end if;
 baseline:=event_private.ensure_daily_rank_reference(p_challenge);
 j:=event_private.ranking_bundle(p_challenge,p_week);
 if j is null then return null;end if;
 weekly:=wk=date_trunc('week',d::timestamp)::date and d>wk;
 foreach category in array array['individual','teams'] loop
  j:=jsonb_set(j,array[category],(select coalesce(jsonb_agg(x.item||jsonb_build_object(
   'rank_change',(baseline->category->(x.item->>'id')->>'total')::int-(x.item->>'total_rank')::int,
   'weekly_rank_change',case when weekly then (baseline->category->(x.item->>'id')->>'week')::int-(x.item->>'weekly_rank')::int end
  ) order by x.ord),'[]'::jsonb) from jsonb_array_elements(j->category) with ordinality x(item,ord)));
 end loop;
 return j;
end$$;
create or replace function public.my_dashboard_summary(p_challenge uuid,p_week date) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare j jsonb; baseline jsonb;
begin
 if not public.event_can_read(p_challenge) then return null;end if;
 if not exists(select 1 from public.memberships m where m.challenge_id=p_challenge and m.user_id=auth.uid()) then return null;end if;
 baseline:=event_private.ensure_daily_rank_reference(p_challenge);
 j:=event_private.my_dashboard_summary(p_challenge,p_week);
 if j is null then return null;end if;
 j:=j||jsonb_build_object('rank_change',(baseline->'individual'->(auth.uid()::text)->>'total')::int-(j->>'rank')::int);
 if jsonb_typeof(j->'team')='object' then
  j:=jsonb_set(j,'{team}',(j->'team')||jsonb_build_object('rank_change',(baseline->'teams'->(j->'team'->>'team_id')->>'total')::int-(j->'team'->>'rank')::int));
 end if;
 return jsonb_set(j,'{activity_feed}',event_private.decorate_feed(p_challenge,j->'activity_feed',auth.uid()));
end$$;
revoke all on function event_private.ensure_daily_rank_reference(uuid),event_private.capture_daily_rank_before_write() from public,anon,authenticated;
revoke all on function public.ranking_bundle(uuid,date),public.my_dashboard_summary(uuid,date) from public,anon,authenticated;
grant execute on function public.ranking_bundle(uuid,date),public.my_dashboard_summary(uuid,date) to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 81 $$;
notify pgrst,'reload schema';
commit;

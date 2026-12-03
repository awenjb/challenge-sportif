-- 055: configurable minimum number of qualifying members.
begin;
alter table public.collective_bonuses add column if not exists participation_mode text not null default 'all';
alter table public.collective_bonuses add column if not exists minimum_members integer not null default 2;
alter table public.collective_bonuses drop constraint if exists collective_participation_check;
alter table public.collective_bonuses add constraint collective_participation_check check(participation_mode in ('all','half','fixed') and minimum_members between 2 and 1000000);
-- Preserve the original two-person minimum. Half rounds upwards.
create or replace function public.collective_required_members(p_mode text,p_min integer,p_size integer)
returns integer language sql immutable set search_path='' as $$
 select case p_mode when 'all' then greatest(2,p_size) when 'half' then greatest(2,ceil(p_size::numeric/2)::int) when 'fixed' then p_min end
$$;
-- Keep the earlier signature for older clients. The original RPC performs all
-- authorization, date validation and audit; its writes and this update are atomic.
create or replace function public.admin_save_collective_bonus(p_challenge uuid,p_id uuid,p_title text,p_description text,p_criterion text,p_rule uuid,p_threshold numeric,p_points numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text,p_visible boolean,p_participation_mode text,p_minimum_members integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare saved uuid;
begin
 if p_participation_mode is null or p_participation_mode not in ('all','half','fixed') or p_minimum_members is null or p_minimum_members<2 or p_minimum_members>1000000 then raise exception 'Nombre de membres invalide';end if;
 saved:=public.admin_save_collective_bonus(p_challenge,p_id,p_title,p_description,p_criterion,p_rule,p_threshold,p_points,p_start,p_end,p_weekdays,p_frequency,p_visible);
 update public.collective_bonuses set participation_mode=p_participation_mode,minimum_members=case when p_participation_mode='fixed' then p_minimum_members else 2 end where id=saved and challenge_id=p_challenge;
 return saved;
end$$;
revoke execute on function public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean,text,integer) from public,anon,authenticated;
grant execute on function public.admin_save_collective_bonus(uuid,uuid,text,text,text,uuid,numeric,numeric,date,date,smallint[],text,boolean,text,integer) to authenticated;
revoke execute on function public.collective_required_members(text,integer,integer) from public,anon,authenticated;

-- The award date is the day the Nth member qualifies, not the last member's date.
create or replace function public.collective_bonus_awards(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,bucket date,activity_date date,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with sizes as (
  select m.team_id,count(*)::int n from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null and (p_team is null or m.team_id=p_team) group by m.team_id
 ), qualified as (
  select e.bonus_id,e.team_id,e.bucket,e.reached_on,
   public.collective_required_members(c.participation_mode,c.minimum_members,s.n) required,
   row_number() over(partition by e.bonus_id,e.team_id,e.bucket order by e.reached_on,e.user_id) rn
  from public.collective_bonus_evaluation(p_challenge,p_team) e join sizes s on s.team_id=e.team_id join public.collective_bonuses c on c.id=e.bonus_id
  where e.reached_on is not null and s.n>=2
 ), achieved as (
  select q.bonus_id,q.team_id,q.bucket,q.reached_on activity_date from qualified q where q.rn=q.required
 ), ranked as (
  select a.*,row_number() over(partition by a.bonus_id,a.team_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select a.bonus_id,a.team_id,a.bucket,a.activity_date,c.points from ranked a join public.collective_bonuses c on c.id=a.bonus_id
 where c.frequency<>'once' or a.rn=1
$$;
create or replace function public.collective_bonus_cards(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
 with wk as (select date_trunc('week',p_week::timestamp)::date d),
 roster as materialized (
  select m.user_id,coalesce(m.display_name,p.display_name) name from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=p_challenge and m.team_id=p_team
 ), config as materialized (
  select b.*,r.label sport,r.unit from public.collective_bonuses b left join public.rules r on r.id=b.rule_id where b.challenge_id=p_challenge and b.enabled and b.visible
 ), progress as materialized (
  select * from public.collective_bonus_evaluation(p_challenge,p_team)
 ), awards as materialized (
  select a.* from public.collective_bonus_awards(p_challenge,p_team) a join config c on c.id=a.bonus_id
 ), slots as (
  select c.id,case when c.criterion='weekly_days' then coalesce(a.bucket,w.d) else c.starts_on end bucket
  from config c cross join wk w left join awards a on a.bonus_id=c.id
  where c.frequency='once' and ((c.starts_on<=w.d+6 and c.ends_on>=w.d) or a.bonus_id is not null)
  union all select c.id,w.d from config c cross join wk w where c.frequency='weekly' and c.starts_on<=w.d+6 and c.ends_on>=w.d
  union all select c.id,d.day::date from config c cross join wk w cross join lateral generate_series(greatest(w.d,c.starts_on)::timestamp,least(w.d+6,c.ends_on)::timestamp,interval '1 day') d(day)
   where c.frequency='daily' and extract(isodow from d.day)::smallint=any(c.weekdays)
 )
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',c.id,'bucket',s.bucket,'title',c.title,'description',c.description,'criterion',c.criterion,'threshold',c.threshold,'points',c.points,'frequency',c.frequency,
  'participation_mode',c.participation_mode,'minimum_members',c.minimum_members,
  'required_members',public.collective_required_members(c.participation_mode,c.minimum_members,(select count(*)::int from roster)),
  'starts_on',c.starts_on,'ends_on',c.ends_on,'weekdays',c.weekdays,'sport',c.sport,'unit',c.unit,'earned_on',a.activity_date,
  'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.name,'progress',coalesce(e.progress,0),'complete',e.reached_on is not null) order by m.name,m.user_id),'[]'::jsonb)
   from roster m left join progress e on e.bonus_id=c.id and e.bucket=s.bucket and e.user_id=m.user_id)
 ) order by (a.activity_date is not null),c.title,s.bucket,c.id),'[]'::jsonb)
 from slots s join config c on c.id=s.id left join awards a on a.bonus_id=s.id and a.bucket=s.bucket
$$;
revoke execute on function public.collective_bonus_awards(uuid,uuid),public.collective_bonus_cards(uuid,uuid,date) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;

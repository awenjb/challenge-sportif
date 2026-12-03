-- 063: default personal, group and collective bonuses. Existing editions are not seeded.
begin;
alter table public.automatic_bonuses add column if not exists selected_rule_ids uuid[] not null default '{}'::uuid[];
alter table public.automatic_bonuses drop constraint if exists automatic_bonuses_criterion_check;
alter table public.automatic_bonuses add constraint automatic_bonuses_criterion_check check(criterion in ('activity','weekly_days','streak','team_points','weekly_diversity','daily_diversity','event_diversity','weekly_points','weekly_quotas','half_quotas','selected_count'));
alter table public.automatic_bonuses drop constraint if exists progress_bonus_criterion_check;
alter table public.automatic_bonuses add constraint progress_bonus_criterion_check check(
 criterion='activity' or (rule_id is null and min_quantity=0 and weekdays=array[1,2,3,4,5,6,7]::smallint[]
 and (criterion in ('team_points','weekly_points') or (threshold=trunc(threshold) and threshold>=1 and threshold<=case when criterion='weekly_days' then 7 when criterion='streak' then 366 else 1000000 end))));
alter table public.automatic_bonuses drop constraint if exists automatic_selected_rules_check;
alter table public.automatic_bonuses add constraint automatic_selected_rules_check check((criterion='selected_count' and cardinality(selected_rule_ids)>0 and array_position(selected_rule_ids,null) is null) or (criterion<>'selected_count' and cardinality(selected_rule_ids)=0));
alter table public.automatic_bonuses drop constraint if exists automatic_event_diversity_check;
alter table public.automatic_bonuses add constraint automatic_event_diversity_check check(criterion<>'event_diversity' or frequency='once');
create or replace function public.validate_bonus_sports() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.criterion='selected_count' then
  perform r.id from public.rules r where r.challenge_id=new.challenge_id and r.id=any(new.selected_rule_ids) order by r.id for key share;
  if (select count(*) from public.rules r where r.challenge_id=new.challenge_id and r.id=any(new.selected_rule_ids))<>cardinality(new.selected_rule_ids) then raise exception 'Sports invalides' using errcode='23514';end if;
 end if;
 return new;
end$$;
drop trigger if exists validate_bonus_sports on public.automatic_bonuses;
create trigger validate_bonus_sports before insert or update of selected_rule_ids,criterion,challenge_id on public.automatic_bonuses for each row execute function public.validate_bonus_sports();
create or replace function public.remove_selected_bonus_sports() returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from public.automatic_bonuses where challenge_id=old.challenge_id and selected_rule_ids=array[old.id];
 update public.automatic_bonuses set selected_rule_ids=array_remove(selected_rule_ids,old.id) where challenge_id=old.challenge_id and old.id=any(selected_rule_ids);
 return old;
end$$;
drop trigger if exists remove_selected_bonus_sports on public.rules;
create trigger remove_selected_bonus_sports before delete on public.rules for each row execute function public.remove_selected_bonus_sports();
revoke execute on function public.validate_bonus_sports(),public.remove_selected_bonus_sports() from public,anon,authenticated;
alter table public.collective_bonuses drop constraint if exists collective_bonuses_criterion_check;
alter table public.collective_bonuses add constraint collective_bonuses_criterion_check check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count','team_size','group_activity','same_day'));
alter table public.collective_bonuses drop constraint if exists collective_same_day_check;
alter table public.collective_bonuses add constraint collective_same_day_check check(criterion<>'same_day' or threshold=1);
create or replace function public.scoped_automatic_bonus_days(p_challenge uuid,p_user uuid,p_team uuid)
returns table(bonus_id uuid,user_id uuid,activity_date date,title text,points numeric)
language sql stable security definer set search_path='' set jit=off as $$
 with config as materialized (
 select * from public.automatic_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), targets as materialized (
 select m.user_id,m.team_id from public.memberships m
 where m.challenge_id=p_challenge and (p_user is null or m.user_id=p_user) and (p_team is null or m.team_id=p_team)
 ), relevant_teams as materialized (
 select distinct t.team_id from targets t where t.team_id is not null
 ), team_members as materialized (
 select m.team_id,m.user_id,count(*) over(partition by m.team_id) team_size
 from public.memberships m join relevant_teams t on t.team_id=m.team_id
 where m.challenge_id=p_challenge and exists(select 1 from config where criterion='team_points')
 ), target_activities as materialized (
 select a.user_id,a.rule_id,a.activity_date,a.quantity
 from targets t join public.activities a on a.challenge_id=p_challenge and a.user_id=t.user_id
 where exists(select 1 from config where criterion<>'team_points')
 ), ordinary as (
 select b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency
 from config b join target_activities a on (b.rule_id is null or a.rule_id=b.rule_id)
 where b.criterion='activity' and a.activity_date between b.starts_on and b.ends_on and extract(isodow from a.activity_date)::smallint=any(b.weekdays)
 group by b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.min_quantity having sum(a.quantity)>=b.min_quantity
 ), active_dates as materialized (
 select distinct b.id,a.user_id,a.activity_date,b.title,b.points,b.frequency,b.criterion,b.threshold
 from config b join target_activities a on a.activity_date between b.starts_on and b.ends_on
 where b.criterion in ('weekly_days','streak')
 ), active_numbered as (
 select d.*,row_number() over(partition by d.id,d.user_id,date_trunc('week',d.activity_date::timestamp) order by d.activity_date) week_n,
 d.activity_date-(row_number() over(partition by d.id,d.user_id order by d.activity_date))::int as island
 from active_dates d
 ), streak_numbered as (
 select d.*,row_number() over(partition by d.id,d.user_id,d.island order by d.activity_date) streak_n from active_numbered d
 ), personal_progress as (
 select d.id,d.user_id,d.activity_date,d.title,d.points,d.frequency from streak_numbered d
 where (d.criterion='weekly_days' and d.week_n=d.threshold) or (d.criterion='streak' and mod(d.streak_n::numeric,d.threshold)=0)
 ), sport_daily as materialized (
 select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
 from team_members m join public.activities a on a.challenge_id=p_challenge and a.user_id=m.user_id where m.team_size>=2
 group by 1,2,3,4
 ), running as (
 select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from sport_daily d
 ), sport_delta as materialized (
 select d.user_id,d.activity_date,d.wk,sum(
 public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 ) points from running d join public.rules r on r.id=d.rule_id group by 1,2,3
 ), team_progress as (
 select b.id,m.team_id,m.team_size,m.user_id,d.wk,d.activity_date,b.threshold,
 sum(d.points) over(partition by b.id,m.user_id,d.wk order by d.activity_date rows unbounded preceding) running_points
 from config b join sport_delta d on d.activity_date between b.starts_on and b.ends_on
 join team_members m on m.user_id=d.user_id where b.criterion='team_points' and m.team_size>=2
 ), member_crossings as materialized (
 select d.id,d.team_id,d.team_size,d.user_id,d.wk,min(d.activity_date) activity_date
 from team_progress d where d.running_points>=d.threshold group by 1,2,3,4,5
 ), team_crossings as materialized (
 select d.id,d.team_id,d.wk,max(d.activity_date) activity_date
 from member_crossings d group by d.id,d.team_id,d.wk,d.team_size having count(*)=d.team_size
 ), team_awards as (
 select b.id,m.user_id,d.activity_date,b.title,b.points,b.frequency
 from team_crossings d join config b on b.id=d.id join targets m on m.team_id=d.team_id
 ), extra_config as materialized (
 select * from config where criterion in ('weekly_diversity','daily_diversity','event_diversity','weekly_points','weekly_quotas','half_quotas','selected_count')
 ), extra_daily as materialized (
 select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q,count(*) n
 from target_activities a where a.activity_date between (select date_trunc('week',min(starts_on)::timestamp)::date from extra_config) and (select max(ends_on) from extra_config)
 group by 1,2,3,4
 ), extra_running as (
 select d.*,sum(d.q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q
 from extra_daily d where exists(select 1 from extra_config where criterion in ('weekly_points','weekly_quotas','half_quotas'))
 ), extra_scores as materialized (
 select d.*,r.full_rate_limit,r.weekly_points_cap,
 case when r.weekly_points_cap is not null or exists(select 1 from extra_config where criterion='weekly_points') then public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end pts,
 case when exists(select 1 from extra_config where criterion='weekly_points') then public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) end before_pts
 from extra_running d join public.rules r on r.id=d.rule_id
 ), extra_signals as (
 select b.id,d.user_id,d.activity_date,
 case when b.criterion='event_diversity' then b.starts_on when b.criterion='daily_diversity' then d.activity_date else d.wk end bucket,
 d.rule_id,case when b.criterion='selected_count' then d.n::numeric else 1::numeric end amount
 from extra_config b join extra_daily d on d.activity_date between b.starts_on and b.ends_on
 where b.criterion in ('weekly_diversity','daily_diversity','event_diversity') or (b.criterion='selected_count' and d.rule_id=any(b.selected_rule_ids))
 union all
 select b.id,d.user_id,d.activity_date,d.wk,d.rule_id,d.pts-d.before_pts from extra_config b join extra_scores d on d.activity_date between b.starts_on and b.ends_on where b.criterion='weekly_points'
 union all
 select b.id,d.user_id,d.activity_date,d.wk,d.rule_id,1::numeric from extra_config b join extra_scores d on d.activity_date between b.starts_on and b.ends_on
 where b.criterion in ('weekly_quotas','half_quotas') and (
 (d.full_rate_limit>0 and d.cumulative_q>=d.full_rate_limit*case when b.criterion='half_quotas' then 0.5 else 1 end)
 or (d.weekly_points_cap>0 and d.pts>=d.weekly_points_cap*case when b.criterion='half_quotas' then 0.5 else 1 end))
 ), extra_increments as (
 select s.id,s.user_id,s.bucket,min(s.activity_date) activity_date,1::numeric amount
 from extra_signals s join extra_config b on b.id=s.id
 where b.criterion in ('weekly_diversity','daily_diversity','event_diversity','weekly_quotas','half_quotas')
 group by s.id,s.user_id,s.bucket,s.rule_id
 union all
 select s.id,s.user_id,s.bucket,s.activity_date,s.amount from extra_signals s join extra_config b on b.id=s.id where b.criterion in ('weekly_points','selected_count')
 ), extra_by_day as (
 select i.id,i.user_id,i.bucket,i.activity_date,sum(i.amount) amount from extra_increments i group by 1,2,3,4
 ), extra_progress as (
 select d.*,sum(d.amount) over(partition by d.id,d.user_id,d.bucket order by d.activity_date rows unbounded preceding) total from extra_by_day d
 ), extra_crossings as (
 select d.id,d.user_id,d.bucket,min(d.activity_date) activity_date from extra_progress d join extra_config b on b.id=d.id
 where d.total>=b.threshold group by 1,2,3
 ), extra_awards as (
 select b.id,d.user_id,min(d.activity_date) activity_date,b.title,b.points,b.frequency
 from extra_crossings d join extra_config b on b.id=d.id
 group by b.id,d.user_id,case when b.criterion='daily_diversity' then date_trunc('week',d.activity_date::timestamp)::date else d.bucket end,b.title,b.points,b.frequency
 ), all_awards as (
 select * from ordinary union all select * from personal_progress union all select * from team_awards union all select * from extra_awards
 ), numbered as (
 select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date) rn from all_awards a
 )
 select a.id,a.user_id,a.activity_date,a.title,a.points from numbered a where a.frequency='daily' or a.rn=1
$$;
create or replace function public.collective_bonus_evaluation(p_challenge uuid,p_team uuid)
returns table(bonus_id uuid,team_id uuid,user_id uuid,bucket date,progress numeric,reached_on date)
language sql stable security definer set search_path='' set jit=off as $$
 with config as materialized (
  select b.* from public.collective_bonuses b where b.challenge_id=p_challenge and b.enabled
 ), roster as materialized (
  select m.user_id,m.team_id from public.memberships m where m.challenge_id=p_challenge and m.team_id is not null
   and (p_team is null or m.team_id=p_team) and exists(select 1 from config)
 ), acts as materialized (
  select a.user_id,m.team_id,a.rule_id,a.activity_date,a.quantity,a.group_member_ids,date_trunc('week',a.activity_date::timestamp)::date wk
  from public.activities a join roster m on m.user_id=a.user_id where a.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.team_id,a.rule_id,a.activity_date,a.wk,sum(a.quantity) q from acts a
  where exists(select 1 from config where criterion in ('sport_points','quota_count')) group by 1,2,3,4,5
 ), running as (
  select d.*,sum(q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q from daily d
 ), sport as materialized (
  select d.*,r.full_rate_limit,r.weekly_points_cap,
   public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
   public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
  from running d join public.rules r on r.id=d.rule_id
 ), quota_dates as (
  select s.user_id,s.team_id,s.rule_id,min(s.activity_date) activity_date from sport s
  where (s.full_rate_limit is not null and s.cumulative_q>=s.full_rate_limit) or (s.weekly_points_cap is not null and s.pts>=s.weekly_points_cap)
  group by s.user_id,s.team_id,s.rule_id,s.wk
 ), personal_bonuses as materialized (
  select b.user_id,b.activity_date from public.bonus_claims b where b.challenge_id=p_challenge and exists(select 1 from config where criterion='bonus_count')
  union all select b.user_id,b.activity_date from (select 1 where exists(select 1 from config where criterion='bonus_count')) gate cross join lateral public.scoped_group_bonus_days(p_challenge,null,p_team) b
  union all select b.user_id,b.activity_date from (select 1 where exists(select 1 from config where criterion='bonus_count')) gate cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,p_team) b
 ), representatives as (
  select distinct on (m.team_id) m.team_id,m.user_id from roster m where exists(select 1 from config where criterion='success_count') order by m.team_id,m.user_id
 ), success_rows as materialized (
  select r.team_id,a.* from representatives r cross join lateral public.base_success_awards_from_bonuses(p_challenge,r.user_id,true,null) a
 ), owned_successes as (
  select a.team_id,a.user_id,a.activity_date,left(a.id,36) definition_id from success_rows a where a.scope='personal'
  union all select m.team_id,m.user_id,a.activity_date,left(a.id,36) from success_rows a join roster m on m.team_id=a.team_id where a.scope='team'
 ), signals as (
  select c.id,a.team_id,a.user_id,a.activity_date,a.rule_id::text distinct_key,
   case when c.criterion='activity' and c.rule_id is not null then a.quantity else 1::numeric end amount
  from config c join acts a on (c.rule_id is null or c.rule_id=a.rule_id)
  where c.criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak')
  union all select c.id,a.team_id,a.user_id,a.activity_date,null::text,1::numeric from config c cross join acts a where c.criterion='group_activity' and cardinality(a.group_member_ids)>0
  union all select c.id,s.team_id,s.user_id,s.activity_date,s.rule_id::text,s.pts-s.before_pts from config c cross join sport s where c.criterion='sport_points'
  union all select c.id,q.team_id,q.user_id,q.activity_date,q.rule_id::text,1::numeric from config c cross join quota_dates q where c.criterion='quota_count'
  union all select c.id,m.team_id,b.user_id,b.activity_date,null::text,1::numeric from config c cross join personal_bonuses b join roster m on m.user_id=b.user_id where c.criterion='bonus_count'
  union all select c.id,a.team_id,a.user_id,a.activity_date,a.definition_id,1::numeric from config c cross join owned_successes a where c.criterion='success_count'
 ), eligible as (
  select s.*,c.criterion,c.threshold,
   case when c.criterion='weekly_days' or c.frequency='weekly' then date_trunc('week',s.activity_date::timestamp)::date when c.frequency='daily' then s.activity_date else c.starts_on end bucket
  from signals s join config c on c.id=s.id
  where s.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
    and extract(isodow from s.activity_date)::smallint=any(c.weekdays)
 ), increments as (
  select e.id,e.team_id,e.user_id,e.bucket,e.activity_date,sum(e.amount) amount from eligible e where e.criterion not in ('diversity','success_count','weekly_days','streak') group by 1,2,3,4,5
  union all select e.id,e.team_id,e.user_id,e.bucket,min(e.activity_date),1::numeric from eligible e where e.criterion in ('diversity','success_count') group by e.id,e.team_id,e.user_id,e.bucket,e.distinct_key
  union all select distinct e.id,e.team_id,e.user_id,e.bucket,e.activity_date,1::numeric from eligible e where e.criterion='weekly_days'
 ), by_day as (
  select i.id,i.team_id,i.user_id,i.bucket,i.activity_date,sum(i.amount) amount from increments i group by 1,2,3,4,5
 ), cumulative as (
  select d.id,d.team_id,d.user_id,d.bucket,d.activity_date,sum(d.amount) over(partition by d.id,d.user_id,d.bucket order by d.activity_date rows unbounded preceding) total from by_day d
 ), streak_days as (
  select d.*,d.activity_date-(row_number() over(partition by d.id,d.user_id,d.bucket order by d.activity_date))::int island
  from (select distinct e.id,e.team_id,e.user_id,e.bucket,e.activity_date from eligible e where e.criterion='streak') d
 ), streak_runs as (
  select d.id,d.team_id,d.user_id,d.bucket,d.activity_date,(row_number() over(partition by d.id,d.user_id,d.bucket,d.island order by d.activity_date))::numeric total from streak_days d
 ), combined as (
  select * from cumulative union all select * from streak_runs
 ), common_dates as (
  select distinct c.id,a.team_id,a.user_id,a.activity_date,
  case when c.frequency='weekly' then a.wk when c.frequency='daily' then a.activity_date else c.starts_on end bucket
  from config c cross join acts a where c.criterion='same_day' and a.activity_date between c.starts_on and least(c.ends_on,(now() at time zone 'America/Toronto')::date)
  and extract(isodow from a.activity_date)::smallint=any(c.weekdays)
 ), roster_sizes as (
  select r.team_id,count(*)::int n from roster r group by r.team_id
 ), common_counts as (
  select d.id,d.team_id,d.bucket,d.activity_date,count(*)::int n from common_dates d group by 1,2,3,4
 ), common_best as (
  select distinct on (d.id,d.team_id,d.bucket) d.*
  from common_counts d join config c on c.id=d.id join roster_sizes s on s.team_id=d.team_id
  order by d.id,d.team_id,d.bucket,(d.n>=public.collective_required_members(c.participation_mode,c.minimum_members,s.n)) desc,
  case when d.n>=public.collective_required_members(c.participation_mode,c.minimum_members,s.n) then d.activity_date end,
  d.n desc,d.activity_date
 )
 select x.id,x.team_id,x.user_id,x.bucket,max(x.total),min(x.activity_date) filter(where x.total>=c.threshold)
 from combined x join config c on c.id=x.id group by x.id,x.team_id,x.user_id,x.bucket
 union all
 select d.id,d.team_id,d.user_id,d.bucket,1::numeric,d.activity_date from common_dates d join common_best b on b.id=d.id and b.team_id=d.team_id and b.bucket=d.bucket and b.activity_date=d.activity_date
$$;
create or replace function public.admin_create_extended_bonus(p_challenge uuid,p_title text,p_criterion text,p_threshold numeric,p_points numeric,p_start date,p_end date,p_frequency text,p_selected_rules uuid[])
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'Période hors de l’édition';end if;
 if p_criterion is null or p_criterion not in ('weekly_diversity','daily_diversity','event_diversity','weekly_points','weekly_quotas','half_quotas','selected_count') then raise exception 'Critère inconnu';end if;
 insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency,selected_rule_ids)
 values(p_challenge,btrim(p_title),p_criterion,p_threshold,p_points,p_start,p_end,p_frequency,coalesce(p_selected_rules,'{}'::uuid[])) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_extended_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge));
 return new_id;
end$$;
revoke execute on function public.admin_create_extended_bonus(uuid,text,text,numeric,numeric,date,date,text,uuid[]) from public,anon,authenticated;
grant execute on function public.admin_create_extended_bonus(uuid,text,text,numeric,numeric,date,date,text,uuid[]) to authenticated;
create or replace function public.admin_create_edition_v4(p_name text,p_start date,p_end date,p_description text,p_sport_preset text,p_personal_successes boolean,p_team_successes boolean,p_personal_bonuses boolean,p_group_bonus boolean,p_collective_bonuses boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; strength uuid[]; mobility uuid[]; sport_count integer; quota_count integer;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_personal_bonuses is null or p_group_bonus is null or p_collective_bonuses is null then raise exception 'Configuration invalide';end if;
 c:=public.admin_create_edition_v3(p_name,p_start,p_end,p_description,p_sport_preset,p_personal_successes,p_team_successes);
 select count(*),count(*) filter(where full_rate_limit>0 or weekly_points_cap>0) into sport_count,quota_count from public.rules where challenge_id=c;
 if p_group_bonus then perform public.admin_configure_group_bonus(c,10,3,2);else perform public.admin_configure_group_bonus(c,0,3,1);end if;
 if p_personal_bonuses then
  select coalesce(array_agg(id order by label),'{}'::uuid[]) into strength from public.rules where challenge_id=c and label in ('Musculation','Entraînement en circuit','Push-ups','Squats','Fentes','Burpees','Planche');
  select coalesce(array_agg(id order by label),'{}'::uuid[]) into mobility from public.rules where challenge_id=c and label in ('Yoga','Pilates','Étirements');
  insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,weekdays,frequency,selected_rule_ids)
  select c,v.title,v.criterion,v.threshold,v.points,v.start_on,v.end_on,v.days,v.frequency,v.rules
  from (values
   ('Jour du Seigneur','activity',1,5,p_start,p_end,array[7]::smallint[],'daily','{}'::uuid[],exists(select 1 from generate_series(0,least(6,p_end-p_start)) g where extract(isodow from p_start+g)=7)),
   ('La régularité paie','weekly_days',6,10,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],exists(select 1 from generate_series(0,p_end-p_start) g group by date_trunc('week',(p_start+g)::timestamp) having count(*)>=6)),
   ('Sur tous les fronts','weekly_diversity',3,10,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],sport_count>=3),
   ('Réveil musculaire','selected_count',1,5,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily',strength,cardinality(strength)>0),
   ('La semaine parfaite','weekly_quotas',3,15,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],quota_count>=3),
   ('Bien commencé','activity',1,5,p_start,p_start,array[1,2,3,4,5,6,7]::smallint[],'once','{}'::uuid[],true),
   ('Jusqu’au bout','activity',1,5,p_end,p_end,array[1,2,3,4,5,6,7]::smallint[],'once','{}'::uuid[],true),
   ('Jamais deux sans trois','daily_diversity',3,5,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],sport_count>=3),
   ('Le compte est bon','weekly_points',100,10,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],true),
   ('À moitié plein','half_quotas',3,10,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily','{}'::uuid[],quota_count>=3),
   ('Tour du propriétaire','event_diversity',10,20,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'once','{}'::uuid[],sport_count>=10),
   ('Qui va piano va sano','selected_count',3,5,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily',mobility,cardinality(mobility)>0)
  ) v(title,criterion,threshold,points,start_on,end_on,days,frequency,rules,compatible) where v.compatible;
 end if;
 if p_collective_bonuses then
  insert into public.collective_bonuses(challenge_id,title,description,criterion,threshold,points,starts_on,ends_on,frequency,participation_mode)
  select c,v.title,v.description,v.criterion,v.threshold,v.points,p_start,p_end,'weekly','all'
  from (values
   ('Personne sur le banc','Chaque membre déclare une activité dans la semaine.','activity_count',1,10,true),
   ('Tous au rendez-vous','Chaque membre est actif au moins 3 jours dans la semaine.','weekly_days',3,15,exists(select 1 from generate_series(0,p_end-p_start) g group by date_trunc('week',(p_start+g)::timestamp) having count(*)>=3)),
   ('Force collective','Chaque membre atteint 50 points sportifs dans la semaine.','sport_points',50,20,true),
   ('Tous terrains','Chaque membre pratique 3 sports différents dans la semaine.','diversity',3,20,sport_count>=3),
   ('Esprit de famille','Chaque membre déclare une activité avec au moins un coéquipier.','group_activity',1,15,true),
   ('Tous pour un','Tous les membres sont actifs le même jour.','same_day',1,10,true)
  ) v(title,description,criterion,threshold,points,compatible) where v.compatible;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'seed_default_bonuses',c::text,jsonb_build_object('personal',p_personal_bonuses,'group',p_group_bonus,'collective',p_collective_bonuses));
 return c;
end$$;
revoke execute on function public.admin_create_edition_v4(text,date,date,text,text,boolean,boolean,boolean,boolean,boolean) from public,anon,authenticated;
grant execute on function public.admin_create_edition_v4(text,date,date,text,text,boolean,boolean,boolean,boolean,boolean) to authenticated;
create or replace function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,coalesce(target.display_name,p.display_name) display_name,target.display_name is not null as custom_name,t.name team_name,
 (target.user_id=auth.uid() or public.is_admin() or coalesce(viewer.team_id=target.team_id,false)) as can_view_statistics,c.starts_on,c.ends_on as planned_end,c.group_bonus_points,c.group_bonus_weekly_limit,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as elapsed_end
 from public.memberships target join public.challenges c on c.id=target.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 left join public.memberships viewer on viewer.challenge_id=target.challenge_id and viewer.user_id=auth.uid()
 where target.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin()) and (viewer.user_id is not null or public.is_admin())
 ), group_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_group_bonus_days(p_challenge,x.user_id,null) a
 ), auto_days as materialized (
 select a.* from allowed x cross join lateral public.scoped_automatic_bonus_days(p_challenge,x.user_id,null) a
 ), group_awards as (
 select a.id,'group-'||b.activity_date::text as bonus_key,'Bonus de groupe'::text as title,b.points
 from group_days b join public.challenges c on c.id=p_challenge
 cross join lateral (
 select x.id from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and cardinality(x.group_member_ids)>=c.group_bonus_min_members order by x.id limit 1
 ) a where b.user_id=p_user
 ), auto_awards as (
 select a.id,b.bonus_id::text||'-'||b.activity_date::text,b.title,b.points
 from auto_days b join public.automatic_bonuses r on r.id=b.bonus_id
 cross join lateral (
 select q.id from (
 select x.id,sum(x.quantity) over(order by x.id rows unbounded preceding) as cumulative_q
 from public.activities x where x.challenge_id=p_challenge and x.user_id=b.user_id and x.activity_date=b.activity_date and (r.rule_id is null or x.rule_id=r.rule_id)
 ) q where q.cumulative_q>=r.min_quantity order by q.id limit 1
 ) a where b.user_id=p_user and r.criterion<>'team_points'
 ), awards(activity_id,bonus_key,title,points) as materialized (
 select * from group_awards union all select * from auto_awards
 ), running as (
 select a.id,a.activity_date,a.rule_id,a.quantity,a.group_member_ids,cardinality(a.group_member_ids)>0 as is_group,
 sum(a.quantity) over(partition by a.rule_id,date_trunc('week',a.activity_date::timestamp) order by a.activity_date,a.id rows unbounded preceding) as cumulative_q
 from public.activities a join allowed x on x.user_id=a.user_id where a.challenge_id=p_challenge
 ), award_tags as (
 select a.activity_id,jsonb_agg(jsonb_build_object('title',a.title,'points',a.points) order by a.title,a.bonus_key) tags from awards a group by a.activity_id
 ), sport_rows as (
 select a.id,a.rule_id,a.activity_date,r.label,r.unit,a.quantity,a.is_group,
 public.compute_rule_points(a.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
 - public.compute_rule_points(a.cumulative_q-a.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) as points
 ,coalesce(t.tags,'[]'::jsonb) as earned_bonuses
 from running a join public.rules r on r.id=a.rule_id left join award_tags t on t.activity_id=a.id
 ), best_friend as (
 select p.id,coalesce(pm.display_name,p.display_name) display_name,count(distinct a.id) as activities
 from running a cross join allowed x cross join lateral unnest(a.group_member_ids) as peer(user_id)
 join public.profiles p on p.id=peer.user_id
 left join public.memberships pm on pm.challenge_id=p_challenge and pm.user_id=p.id
 where peer.user_id<>p_user and x.can_view_statistics
 group by p.id,coalesce(pm.display_name,p.display_name)
 order by count(distinct a.id) desc,coalesce(pm.display_name,p.display_name),p.id limit 1
 ), favorite as (
 select a.rule_id,a.label,sum(a.points) points from sport_rows a group by a.rule_id,a.label
 having sum(a.points)>0 order by sum(a.points) desc,a.label,a.rule_id limit 1
 ), bonus_rows as (
 select b.id::text as id,b.activity_date,e.title as label,b.points,'qr'::text as kind
 from public.bonus_claims b join public.bonus_events e on e.id=b.event_id join allowed x on x.user_id=b.user_id where b.challenge_id=p_challenge
 union all
 select 'group-'||b.activity_date::text,b.activity_date,'Bonus de groupe',b.points,'group'
 from group_days b
 union all select b.bonus_id::text||'-'||b.activity_date::text,b.activity_date,b.title,b.points,'automatic' from auto_days b
 ), sport_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from sport_rows
 ), bonus_totals as (
 select coalesce(sum(points),0) as total,
 coalesce(sum(points) filter(where activity_date>=date_trunc('week',p_week::timestamp)::date and activity_date<date_trunc('week',p_week::timestamp)::date+7),0) as weekly
 from bonus_rows
 ), stats_days as (
 select activity_date,sum(sport_points) sport_points,sum(bonus_points) bonus_points,sum(activities) activities
 from (
   select activity_date,points sport_points,0::numeric bonus_points,1::integer activities from sport_rows
   union all select activity_date,0::numeric,points,0 from bonus_rows
 ) d where coalesce(p_offset,0)<=0 group by activity_date
 ), stats_sports as (
 select rule_id,label,unit,sum(quantity) quantity,sum(points) points,count(*) activities
 from sport_rows where coalesce(p_offset,0)<=0 group by rule_id,label,unit
 ), rows as (
 select * from sport_rows order by activity_date desc,id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'custom_name',case when x.user_id=auth.uid() then x.custom_name else null end,'team',x.team_name,'points',st.total+bt.total,'weekly_points',st.weekly+bt.weekly,
 'total',(select count(*) from sport_rows),
 -- Fingerprint the complete scored history, not just the current page.
 'history_version',(select md5(coalesce(string_agg(md5((case when x.can_view_statistics then to_jsonb(a) else to_jsonb(a)-'earned_bonuses' end)::text),'' order by a.activity_date desc,a.id),'')) from sport_rows a),
 'can_view_statistics',x.can_view_statistics,
 'statistics',case when x.can_view_statistics and coalesce(p_offset,0)<=0 then jsonb_build_object(
   'starts_on',x.starts_on,'ends_on',x.elapsed_end,
   'streak_bonuses',(select coalesce(jsonb_agg(jsonb_build_object(
     'id',b.id,'title',b.title,'threshold',b.threshold,'points',b.points,'frequency',b.frequency,
     'starts_on',b.starts_on,'ends_on',b.ends_on,
     'earned_count',(select count(*) from bonus_rows a where a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text)
   ) order by b.starts_on,b.title,b.id),'[]'::jsonb) from public.automatic_bonuses b
   where b.challenge_id=p_challenge and b.criterion='streak' and b.enabled and b.show_profile_progress),
   'bonus_max',greatest(bt.total,
     -- At most the configured number of distinct eligible days per Monday-based week.
     coalesce((select sum(least(x.group_bonus_weekly_limit,
       least(x.planned_end,w.monday+6)-greatest(x.starts_on,w.monday)+1)*x.group_bonus_points)
       from (select date_trunc('week',x.starts_on::timestamp)::date+7*n as monday
         from generate_series(0,(date_trunc('week',x.planned_end::timestamp)::date-date_trunc('week',x.starts_on::timestamp)::date)/7) n) w),0)
     -- One QR claim per event; keep points already earned even if the event is disabled.
     +coalesce((select sum(coalesce(b.points,e.points)) from public.bonus_events e
       left join public.bonus_claims b on b.event_id=e.id and b.user_id=x.user_id
       where e.challenge_id=p_challenge and (b.id is not null or (e.enabled and e.starts_on<=x.planned_end and e.ends_on>=x.starts_on))),0)
     -- Upper bound for each recurrence, limited to the scheduled edition.
     +coalesce((select sum(a.points*case when a.frequency='once' then least(d.n,1) else d.n end)
       from public.automatic_bonuses a cross join lateral (
         select case
           when a.criterion='weekly_days' then (select count(*) from (select date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp) wk from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g group by 1 having count(*)>=a.threshold) w)
           when a.criterion in ('team_points','weekly_diversity','daily_diversity','weekly_points','weekly_quotas','half_quotas','selected_count') then (select count(distinct date_trunc('week',(greatest(a.starts_on,x.starts_on)+g)::timestamp)) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g)
           when a.criterion='streak' then floor(greatest(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)+1)/a.threshold)
           else (select count(*) from generate_series(0,least(a.ends_on,x.planned_end)-greatest(a.starts_on,x.starts_on)) g where extract(isodow from greatest(a.starts_on,x.starts_on)+g)::smallint=any(a.weekdays))
         end n
       ) d where a.challenge_id=p_challenge and a.enabled),0)),
   'days',(select coalesce(jsonb_agg(to_jsonb(d) order by d.activity_date),'[]'::jsonb) from stats_days d),
   'sports',(select coalesce(jsonb_agg(to_jsonb(a) order by a.points desc,a.label,a.rule_id),'[]'::jsonb) from stats_sports a)
 ) else null end,
 'quota_count',case when x.can_view_statistics then coalesce((select q.n from public.quota_counts(p_challenge,x.user_id) q where q.user_id=x.user_id),0) else null end,
 'sport_total',st.total,
 'favorite_activity',case when x.can_view_statistics then (select jsonb_build_object('label',f.label,'points',f.points) from favorite f) else null end,
 'best_friend',(select jsonb_build_object('name',f.display_name,'activities',f.activities) from best_friend f),
 'rows',(select coalesce(jsonb_agg(case when x.can_view_statistics then to_jsonb(r) else to_jsonb(r)-'earned_bonuses' end order by r.activity_date desc,r.id),'[]'::jsonb) from rows r),
 'bonus_rows',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(b) order by b.activity_date desc,b.kind,b.id),'[]'::jsonb) from bonus_rows b) else '[]'::jsonb end,
 'success_catalog',case when x.can_view_statistics then (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled) else '[]'::jsonb end,
 'honors',case when x.can_view_statistics then (select coalesce(jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.label,h.id),'[]'::jsonb) from public.scoped_successes(p_challenge,p_user) h) else '[]'::jsonb end,
 'bonus_total',case when x.can_view_statistics then bt.total else null end)
 from allowed x cross join sport_totals st cross join bonus_totals bt
$$;
create or replace function public.featured_bonuses(p_challenge uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with allowed as (
    select c.* from public.challenges c
    where c.id = p_challenge and not c.archived
      and c.ends_on >= (now() at time zone 'America/Toronto')::date
      and public.app_active()
      and (c.status = 'published' or (c.status = 'draft' and public.is_admin()))
  ), offers as (
    select e.id, 'qr'::text kind, e.title, e.description, e.points,
      e.starts_on, e.ends_on, null::uuid rule_id, null::text sport,
      null::text unit, null::numeric min_quantity, null::smallint[] weekdays,
      'once'::text frequency, null::integer min_members, null::integer weekly_limit, null::text criterion, null::numeric threshold, '{}'::text[] selected_sports
    from public.bonus_events e join allowed c on c.id = e.challenge_id
    where e.featured and e.enabled
      and e.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select b.id, 'automatic', b.title, '', b.points, b.starts_on, b.ends_on,
      b.rule_id, r.label, r.unit, b.min_quantity, b.weekdays, b.frequency, null::integer, null::integer, b.criterion, b.threshold,
      array(select sr.label from public.rules sr where sr.challenge_id=b.challenge_id and sr.id=any(b.selected_rule_ids) order by sr.label)
    from public.automatic_bonuses b join allowed c on c.id = b.challenge_id
    left join public.rules r on r.id = b.rule_id
    where b.featured and b.enabled
      and b.ends_on >= (now() at time zone 'America/Toronto')::date

    union all
    select c.id, 'group', 'Bonus de groupe', '', c.group_bonus_points,
      c.starts_on, c.ends_on, null::uuid, null::text, null::text,
      null::numeric, null::smallint[], 'weekly', c.group_bonus_min_members, c.group_bonus_weekly_limit, null::text, null::numeric, '{}'::text[]
    from allowed c
    where c.group_bonus_featured and c.group_bonus_points > 0
  )
  select coalesce(jsonb_agg(to_jsonb(o) order by o.starts_on, o.title, o.kind, o.id), '[]'::jsonb)
  from offers o;
$$;
-- Read-only catalogue: no roster, user data or hidden bonuses exposed.
create or replace function public.collective_bonus_catalog(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'title',b.title,'description',b.description,'criterion',b.criterion,'threshold',b.threshold,'points',b.points,'starts_on',b.starts_on,'ends_on',b.ends_on,'weekdays',b.weekdays,'frequency',b.frequency,'sport',r.label,'unit',r.unit,'participation_mode',b.participation_mode,'minimum_members',b.minimum_members) order by b.starts_on,b.title,b.id),'[]'::jsonb)
 from public.collective_bonuses b join public.challenges c on c.id=b.challenge_id left join public.rules r on r.id=b.rule_id
 where b.challenge_id=p_challenge and b.enabled and b.visible and b.ends_on>=(now() at time zone 'America/Toronto')::date and public.app_active()
 and (c.status='published' or (c.status='draft' and public.can_manage_event(c.id))) and not c.archived
$$;
revoke execute on function public.collective_bonus_catalog(uuid) from public,anon,authenticated;
grant execute on function public.collective_bonus_catalog(uuid) to authenticated;
notify pgrst,'reload schema';
commit;

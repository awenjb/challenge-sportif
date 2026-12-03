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
 from target_activities a where exists(select 1 from extra_config)
 group by 1,2,3,4
 ), extra_running as (
 select d.*,sum(d.q) over(partition by d.user_id,d.rule_id,d.wk order by d.activity_date rows unbounded preceding) cumulative_q
 from extra_daily d where exists(select 1 from extra_config where criterion in ('weekly_points','weekly_quotas','half_quotas'))
 ), extra_scores as materialized (
 select d.*,r.full_rate_limit,r.weekly_points_cap,
 public.compute_rule_points(d.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts,
 public.compute_rule_points(d.cumulative_q-d.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) before_pts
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
 if p_criterion not in ('weekly_diversity','daily_diversity','event_diversity','weekly_points','weekly_quotas','half_quotas','selected_count') then raise exception 'Critère inconnu';end if;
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
 if p_group_bonus then perform public.admin_configure_group_bonus(c,10,3,2);end if;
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
notify pgrst,'reload schema';
commit;

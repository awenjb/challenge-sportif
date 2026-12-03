-- 061: optional default edition content and reusable single-session / multi-sport successes.
begin;
alter table public.event_successes add column if not exists required_rule_ids uuid[] not null default '{}'::uuid[];
alter table public.event_successes drop constraint if exists event_successes_criterion_check;
alter table public.event_successes add constraint event_successes_criterion_check check(criterion in ('first_activity','activity','activity_count','diversity','weekly_days','streak','sport_points','bonus_count','quota_count','success_count','team_size','single_activity','specific_sports'));
-- The two original anonymous checks restrict a single rule and decimal thresholds.
do $$declare r record;begin
 for r in select conname,pg_get_constraintdef(oid) def from pg_constraint where conrelid='public.event_successes'::regclass and contype='c' loop
  if (r.def like '%rule_id IS NULL%' and r.def like '%first_activity%' and r.def like '%activity_count%')
    or (r.def like '%trunc(threshold)%' and r.def like '%sport_points%') then
   execute format('alter table public.event_successes drop constraint %I',r.conname);
  end if;
 end loop;
end$$;
alter table public.event_successes drop constraint if exists success_rule_criterion_check;
alter table public.event_successes add constraint success_rule_criterion_check check(criterion in ('first_activity','activity','activity_count','single_activity') or rule_id is null);
alter table public.event_successes drop constraint if exists success_threshold_integral_check;
alter table public.event_successes add constraint success_threshold_integral_check check(criterion in ('activity','sport_points','single_activity') or threshold=trunc(threshold));
alter table public.event_successes drop constraint if exists success_specific_sports_check;
alter table public.event_successes add constraint success_specific_sports_check check(
 (criterion='specific_sports' and rule_id is null and cardinality(required_rule_ids)>=2 and threshold=cardinality(required_rule_ids) and array_position(required_rule_ids,null) is null)
 or (criterion<>'specific_sports' and cardinality(required_rule_ids)=0));
alter table public.event_successes drop constraint if exists success_single_rule_check;
alter table public.event_successes add constraint success_single_rule_check check(criterion<>'single_activity' or rule_id is not null);
-- Validate all requested sports against the same edition; mirror the existing
-- single-rule ON DELETE CASCADE when a required sport is removed.
create or replace function public.validate_success_sports() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.criterion='specific_sports' then
  if tg_op='UPDATE' then
   if new.criterion=old.criterion and new.required_rule_ids=old.required_rule_ids and new.challenge_id=old.challenge_id then return new;end if;
  end if;
  perform r.id from public.rules r where r.challenge_id=new.challenge_id and r.id=any(new.required_rule_ids) order by r.id for key share;
  if (select count(*) from public.rules r where r.challenge_id=new.challenge_id and r.id=any(new.required_rule_ids))<>cardinality(new.required_rule_ids) then
   raise exception 'Choisir des sports différents de cette édition' using errcode='23514';
  end if;
 end if;
 return new;
end$$;
drop trigger if exists validate_success_sports on public.event_successes;
create trigger validate_success_sports before insert or update of criterion,required_rule_ids,challenge_id on public.event_successes for each row execute function public.validate_success_sports();
create or replace function public.remove_multisport_successes() returns trigger language plpgsql security definer set search_path='' as $$
begin
 delete from public.event_successes where challenge_id=old.challenge_id and old.id=any(required_rule_ids);
 return old;
end$$;
drop trigger if exists remove_multisport_successes on public.rules;
create trigger remove_multisport_successes before delete on public.rules for each row execute function public.remove_multisport_successes();
revoke execute on function public.validate_success_sports(),public.remove_multisport_successes() from public,anon,authenticated;
create or replace function public.base_success_awards_from_bonuses(p_challenge uuid,p_user uuid,p_include_peers boolean,p_bonus_rows jsonb)
returns table(id text,activity_date date,label text,description text,scope text,icon text,user_id uuid)
language sql stable security definer set search_path='' set jit=off as $$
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
  union all select c.id,a.user_id,a.activity_date,a.rule_id,c.threshold from config c join acts a on a.rule_id=c.rule_id and a.quantity>=c.threshold where c.criterion='single_activity'
  union all select c.id,a.user_id,a.activity_date,a.rule_id,1::numeric from config c join acts a on a.rule_id=any(c.required_rule_ids) where c.criterion='specific_sports'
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
  select id,user_id,bucket,activity_date,sum(amount) amount from eligible where criterion not in ('diversity','specific_sports','weekly_days','streak') group by 1,2,3,4
  union all select id,user_id,bucket,min(activity_date),1::numeric from eligible where criterion in ('diversity','specific_sports') group by id,user_id,bucket,rule_id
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
 ), crossings as (
  select x.id,x.user_id,x.bucket,min(x.activity_date) activity_date
  from (select id,user_id,bucket,activity_date,total from cumulative union all select id,user_id,bucket,activity_date,total from streak_runs) x
  join config c on c.id=x.id where x.total>=c.threshold group by 1,2,3
 ), achieved as (
  select x.id,x.bucket,x.activity_date,x.user_id from crossings x join config c on c.id=x.id where c.scope='personal' and (p_include_peers or x.user_id=p_user)
  union all
  select x.id,x.bucket,max(x.activity_date),null::uuid from crossings x join config c on c.id=x.id where c.scope='team' group by 1,2
  having count(*)=(select count(*) from members) and count(*)>=2
  union all
  select c.id,c.starts_on,d.activity_date,null::uuid
  from config c cross join own o cross join lateral public.team_size_crossing(p_challenge,o.team_id,c.threshold::int,c.starts_on,c.ends_on,c.weekdays) d
  where c.criterion='team_size' and c.scope='team'
 ), ordered as (
  select a.*,row_number() over(partition by a.id,a.user_id order by a.activity_date,a.bucket) rn from achieved a
 )
 select c.id::text||'-'||a.bucket::text,a.activity_date,c.title,c.description,c.scope,c.icon,a.user_id
 from ordered a join config c on c.id=a.id where c.frequency<>'once' or a.rn=1
 order by a.activity_date desc,c.title,c.id,a.bucket
$$;
create or replace function public.admin_save_success_v2(p_challenge uuid,p_id uuid,p_title text,p_description text,p_scope text,p_criterion text,p_rule uuid,p_threshold numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text,p_icon text,p_required_rules uuid[])
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; saved uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_start>p_end then raise exception 'Période hors de l’édition';end if;
 if p_id is null then
  insert into public.event_successes(challenge_id,title,description,scope,criterion,rule_id,threshold,starts_on,ends_on,weekdays,frequency,icon,required_rule_ids)
  values(p_challenge,btrim(p_title),coalesce(p_description,''),p_scope,p_criterion,p_rule,p_threshold,p_start,p_end,p_weekdays,p_frequency,p_icon,coalesce(p_required_rules,'{}'::uuid[])) returning id into saved;
 else
  update public.event_successes set title=btrim(p_title),description=coalesce(p_description,''),scope=p_scope,criterion=p_criterion,rule_id=p_rule,threshold=p_threshold,starts_on=p_start,ends_on=p_end,weekdays=p_weekdays,frequency=p_frequency,icon=p_icon,required_rule_ids=coalesce(p_required_rules,'{}'::uuid[])
  where id=p_id and challenge_id=p_challenge returning id into saved;
  if not found then raise exception 'Succès introuvable';end if;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_success',saved::text,jsonb_build_object('challenge_id',p_challenge));
 return saved;
end$$;
revoke execute on function public.admin_save_success_v2(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text,uuid[]) from public,anon,authenticated;
grant execute on function public.admin_save_success_v2(uuid,uuid,text,text,text,text,uuid,numeric,date,date,smallint[],text,text,uuid[]) to authenticated;
-- Keep the original API unchanged for existing clients and integration tests.
create or replace function public.admin_create_edition_v2(p_name text,p_start date,p_end date,p_description text,p_default_rules boolean,p_personal_successes boolean,p_team_successes boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; max_size integer;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_default_rules is null or p_personal_successes is null or p_team_successes is null then raise exception 'Configuration initiale invalide';end if;
 c:=public.admin_create_edition(p_name,p_start,p_end,p_description);
 if not p_default_rules then delete from public.rules where challenge_id=c;end if;
 select max_team_size into max_size from public.challenges where id=c;
 insert into public.event_successes(challenge_id,title,description,scope,criterion,threshold,icon,rule_id,required_rule_ids,starts_on,ends_on,weekdays,frequency)
 select c,v.title,v.description,v.scope,v.criterion,v.threshold,v.icon,r.id,
 case when v.criterion='specific_sports' then array(select id from public.rules where challenge_id=c and label in ('Course','Natation','Vélo') order by label) else '{}'::uuid[] end,
 p_start,p_end,case when v.title='Coureur du dimanche' then array[7]::smallint[] else array[1,2,3,4,5,6,7]::smallint[] end,v.frequency
 from (values
  (1,'Le premier pas','Déclarer sa première activité.','personal','first_activity',1,'flag:bronze',null,'once'),
  (2,'En mouvement','Déclarer 10 activités.','personal','activity_count',10,'activity:bronze',null,'once'),
  (3,'Inépuisable','Déclarer 25 activités.','personal','activity_count',25,'activity:silver',null,'once'),
  (4,'Machine de guerre','Déclarer 50 activités.','personal','activity_count',50,'activity:gold',null,'once'),
  (5,'Sur sa lancée','Être actif 3 jours consécutifs.','personal','streak',3,'flame:bronze',null,'once'),
  (6,'Tout feu tout flamme','Être actif 7 jours consécutifs.','personal','streak',7,'flame:ruby',null,'once'),
  (7,'Impossible à arrêter','Être actif 14 jours consécutifs.','personal','streak',14,'flame:amethyst',null,'once'),
  (8,'Explorateur','Pratiquer 3 sports différents.','personal','diversity',3,'compass:sapphire',null,'once'),
  (9,'Touche-à-tout','Pratiquer 7 sports différents.','personal','diversity',7,'compass:amethyst',null,'once'),
  (10,'Pleine puissance','Atteindre 100 points sportifs.','personal','sport_points',100,'bolt:bronze',null,'once'),
  (11,'Haute tension','Atteindre 500 points sportifs.','personal','sport_points',500,'bolt:silver',null,'once'),
  (12,'Énergie illimitée','Atteindre 1 000 points sportifs.','personal','sport_points',1000,'bolt:gold',null,'once'),
  (13,'Coureur du dimanche','Déclarer une activité de course un dimanche.','personal','activity_count',1,'sport-run:gold','Course','weekly'),
  (14,'Triathlète','Déclarer au moins une activité de natation, de course et de vélo.','personal','specific_sports',3,'medal:emerald',null,'once'),
  (15,'Marche ou crève','Marcher au moins 5 km en une seule activité.','personal','single_activity',5,'footprints:amethyst','Marche','once'),
  (15.5,'Ça rame!','Déclarer une première activité d’aviron.','personal','first_activity',1,'sport-row:sapphire','Aviron','once'),
  (16,'Le duo','Former une équipe d’au moins 2 membres.','team','team_size',2,'team:bronze',null,'once'),
  (17,'Puissance 4','Former une équipe d’au moins 4 membres.','team','team_size',4,'team:silver',null,'once'),
  (18,'Plus on est de fous, plus on rit!','Former une équipe d’au moins 6 membres.','team','team_size',6,'crown:gold',null,'once'),
  (19,'Tous en mouvement','Chaque membre déclare une première activité.','team','first_activity',1,'flag:sapphire',null,'once'),
  (20,'Unis dans l’effort','Chaque membre est actif 3 jours consécutifs.','team','streak',3,'flame:ruby',null,'once'),
  (21,'Les invincibles','Chaque membre atteint 500 points sportifs.','team','sport_points',500,'trophy:amethyst',null,'once')
 ) v(n,title,description,scope,criterion,threshold,icon,sport,frequency)
 left join public.rules r on r.challenge_id=c and r.label=v.sport
 where ((v.scope='personal' and p_personal_successes) or (v.scope='team' and p_team_successes))
 and (v.sport is null or r.id is not null)
 and (v.criterion<>'specific_sports' or (select count(*) from public.rules where challenge_id=c and label in ('Course','Natation','Vélo'))=3)
 and (v.criterion<>'streak' or v.threshold<=p_end-p_start+1)
 and (v.criterion<>'team_size' or max_size is null or v.threshold<=max_size)
 and (v.title<>'Coureur du dimanche' or exists(select 1 from generate_series(0,least(6,p_end-p_start)) g where extract(isodow from p_start+g)=7))
 order by v.n;
 return c;
end$$;
revoke execute on function public.admin_create_edition_v2(text,date,date,text,boolean,boolean,boolean) from public,anon,authenticated;
grant execute on function public.admin_create_edition_v2(text,date,date,text,boolean,boolean,boolean) to authenticated;
notify pgrst,'reload schema';
commit;

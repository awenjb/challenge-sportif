-- 091: one physical declaration, multiple independently scored events.
-- Keep provenance private: existing activity IDs, policies, rankings and edits
-- remain unchanged. The batch also makes retrying a lost response idempotent.
begin;
create table event_private.activity_declarations (
 user_id uuid not null references public.profiles(id) on delete cascade,
 id uuid not null,
 origin_event uuid not null,
 origin_target uuid not null,
 origin_kind text not null check(origin_kind in ('challenge','program')),
 primary key(user_id,id)
);
create table event_private.activity_declaration_challenges (
 activity_id uuid primary key references public.activities(id) on delete cascade,
 user_id uuid not null,
 declaration_id uuid not null,
 foreign key(user_id,declaration_id) references event_private.activity_declarations(user_id,id) on delete cascade
);
create index activity_declaration_challenges_batch on event_private.activity_declaration_challenges(user_id,declaration_id);
create table event_private.activity_declaration_programs (
 session_id uuid not null,user_id uuid not null,declaration_id uuid not null,
 primary key(session_id,user_id),
 foreign key(session_id,user_id) references public.program_activities(session_id,user_id) on delete cascade,
 foreign key(user_id,declaration_id) references event_private.activity_declarations(user_id,id) on delete cascade
);
create index activity_declaration_programs_batch on event_private.activity_declaration_programs(user_id,declaration_id);
alter table event_private.activity_declarations enable row level security;
alter table event_private.activity_declaration_challenges enable row level security;
alter table event_private.activity_declaration_programs enable row level security;
revoke all on event_private.activity_declarations,event_private.activity_declaration_challenges,event_private.activity_declaration_programs from public,anon,authenticated;

-- The selected sport and unit are read from the actual rule/session, not from
-- client-supplied labels. Matching is deliberately conservative.
create or replace function event_private.declaration_source(p_event uuid,p_target uuid,p_kind text,p_date date)
returns table(sport text,unit text) language sql stable security definer set search_path='' as $$
 select r.label,r.unit from public.rules r join public.challenges c on c.id=r.challenge_id
 where p_kind='challenge' and c.event_type='challenge' and c.id=p_event and r.id=p_target and public.can_log(c.id,p_date)
 union all
 select s.sport,s.unit from public.program_sessions s join public.challenges c on c.id=s.challenge_id
 where p_kind='program' and c.event_type='program' and c.id=p_event and s.id=p_target
 and s.session_date=p_date and not s.is_rest and not s.cancelled and public.can_log(c.id,p_date)
$$;
create or replace function event_private.declaration_options(p_event uuid,p_target uuid,p_kind text,p_date date)
returns table(event_id uuid,event_name text,kind text,target_id uuid,title text)
language sql stable security definer set search_path='' set jit=off as $$
 with source as materialized (select * from event_private.declaration_source(p_event,p_target,p_kind,p_date)),
 eligible as materialized (
  select c.id,c.name,c.event_type from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and c.id<>p_event and c.status='published' and not c.archived
   and (now() at time zone 'America/Toronto')::date between c.starts_on and c.ends_on
   and p_date between c.starts_on and c.ends_on
 ), matches as (
  select c.id,c.name,r.id rid,r.label,count(*) over(partition by c.id) n
  from eligible c join public.rules r on r.challenge_id=c.id cross join source s
  where c.event_type='challenge' and lower(btrim(r.label))=lower(btrim(s.sport))
    and lower(btrim(r.unit))=lower(btrim(s.unit))
 )
 select m.id,m.name,'challenge'::text,m.rid,m.label from matches m where m.n=1
 union all
 select c.id,c.name,'program',s.id,s.title from eligible c join public.program_sessions s on s.challenge_id=c.id
 cross join source src
 where c.event_type='program' and s.session_date=p_date and not s.is_rest and not s.cancelled
 and lower(btrim(s.sport))=lower(btrim(src.sport)) and lower(btrim(s.unit))=lower(btrim(src.unit))
 and not exists(select 1 from public.program_activities a where a.session_id=s.id and a.user_id=auth.uid())
$$;
create or replace function public.my_declaration_targets(p_event uuid,p_target uuid,p_kind text,p_date date)
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(o) order by o.kind,o.event_name,o.title,o.target_id),'[]'::jsonb)
 from event_private.declaration_options(p_event,p_target,p_kind,p_date) o
$$;
revoke all on function event_private.declaration_source(uuid,uuid,text,date),event_private.declaration_options(uuid,uuid,text,date),public.my_declaration_targets(uuid,uuid,text,date) from public,anon,authenticated;
grant execute on function public.my_declaration_targets(uuid,uuid,text,date) to authenticated;

create or replace function public.declare_activity_across_events(
 p_event uuid,p_target uuid,p_kind text,p_date date,p_quantity numeric,p_group_ids uuid[],
 p_targets jsonb,p_request_id uuid
) returns jsonb language plpgsql volatile security definer set search_path='' set jit=off as $$
declare uid uuid:=auth.uid(); existing event_private.activity_declarations%rowtype;
 destinations jsonb; target record; created_id uuid; origin_row jsonb; n integer;
begin
 if uid is null or not public.app_active() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_event is null or p_target is null or p_request_id is null or p_kind is null or p_kind not in ('challenge','program')
  or p_date is null or p_quantity is null or p_quantity<=0 or p_quantity>1000000
  or p_targets is null or jsonb_typeof(p_targets)<>'array'
  then raise exception 'Déclaration invalide';end if;
 if jsonb_array_length(p_targets)>100 then raise exception 'Trop d’événements sélectionnés';end if;
 -- Same request ID is scoped to the authenticated user. Never create duplicates
 -- on a retry after the database committed but the browser lost the response.
 perform pg_advisory_xact_lock(hashtextextended('zechallenge-declaration:'||uid::text||':'||p_request_id::text,0));
 select * into existing from event_private.activity_declarations b where b.user_id=uid and b.id=p_request_id;
 if found then
  if (existing.origin_event,existing.origin_target,existing.origin_kind) is distinct from (p_event,p_target,p_kind) then
   raise exception 'Identifiant de déclaration déjà utilisé';
  end if;
  select to_jsonb(a) into origin_row from event_private.activity_declaration_challenges l join public.activities a on a.id=l.activity_id
  where l.user_id=uid and l.declaration_id=p_request_id and a.challenge_id=p_event and a.user_id=uid;
  if p_kind='program' and not exists(select 1 from event_private.activity_declaration_programs l
   where l.user_id=uid and l.declaration_id=p_request_id and l.session_id=p_target) then
   raise exception 'Cette déclaration a été supprimée';
  elsif p_kind='challenge' and origin_row is null then raise exception 'Cette déclaration a été supprimée';end if;
  select (select count(*) from event_private.activity_declaration_challenges l where l.user_id=uid and l.declaration_id=p_request_id)
   +(select count(*) from event_private.activity_declaration_programs l where l.user_id=uid and l.declaration_id=p_request_id) into n;
  return jsonb_build_object('activity',origin_row,'count',n);
 end if;
 if not exists(select 1 from event_private.declaration_source(p_event,p_target,p_kind,p_date)) then
  raise exception 'Cette activité n’est plus déclarable' using errcode='42501';
 end if;
 -- Match only server-authorized options. Reject stale or forged selections as
 -- a whole rather than record a surprising subset.
 destinations:='[]'::jsonb;
 if jsonb_array_length(p_targets)>0 then
 select coalesce(jsonb_agg(to_jsonb(o)),'[]'::jsonb) into destinations
 from event_private.declaration_options(p_event,p_target,p_kind,p_date) o
 join jsonb_to_recordset(p_targets) t(kind text,target_id uuid) on t.kind=o.kind and t.target_id=o.target_id;
 end if;
 if jsonb_array_length(destinations)<>jsonb_array_length(p_targets)
  or (select count(distinct t.event_id) from jsonb_to_recordset(destinations) t(event_id uuid))<>jsonb_array_length(destinations)
 then raise exception 'Un événement ou une séance n’est plus disponible. Actualise les choix et réessaie.' using errcode='42501';end if;
 destinations:=destinations||jsonb_build_array(jsonb_build_object('event_id',p_event,'kind',p_kind,'target_id',p_target));
 -- Keep cross-event lock acquisition in a consistent order, including ranking
 -- invalidation and first-write daily reference triggers.
 perform 1 from public.challenges c join jsonb_to_recordset(destinations) t(event_id uuid) on t.event_id=c.id
 order by c.id for share of c;
 if not exists(select 1 from event_private.declaration_source(p_event,p_target,p_kind,p_date))
  or exists(select 1 from jsonb_to_recordset(destinations) t(event_id uuid,kind text,target_id uuid)
   where t.event_id<>p_event and not exists(select 1 from event_private.declaration_options(p_event,p_target,p_kind,p_date) o
    where o.event_id=t.event_id and o.kind=t.kind and o.target_id=t.target_id))
 then raise exception 'Un événement n’est plus disponible' using errcode='42501';end if;
 insert into event_private.activity_declarations(user_id,id,origin_event,origin_target,origin_kind)
 values(uid,p_request_id,p_event,p_target,p_kind);
 for target in select * from jsonb_to_recordset(destinations) t(event_id uuid,kind text,target_id uuid) order by t.event_id loop
  if target.kind='challenge' then
   insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,group_member_ids)
   values(target.event_id,uid,target.target_id,p_date,p_quantity,case when target.event_id=p_event then coalesce(p_group_ids,'{}'::uuid[]) else '{}'::uuid[] end)
   returning id into created_id;
   insert into event_private.activity_declaration_challenges values(created_id,uid,p_request_id);
   if target.event_id=p_event then select to_jsonb(a) into origin_row from public.activities a where a.id=created_id;end if;
  else
   perform training_private.loggable(target.event_id,target.target_id);
   -- A concurrent declaration must never be overwritten by a copied activity.
   insert into public.program_activities(challenge_id,session_id,user_id,quantity)
   values(target.event_id,target.target_id,uid,p_quantity);
   insert into event_private.activity_declaration_programs values(target.target_id,uid,p_request_id);
  end if;
 end loop;
 return jsonb_build_object('activity',origin_row,'count',jsonb_array_length(destinations));
end$$;
revoke all on function public.declare_activity_across_events(uuid,uuid,text,date,numeric,uuid[],jsonb,uuid) from public,anon,authenticated;
grant execute on function public.declare_activity_across_events(uuid,uuid,text,date,numeric,uuid[],jsonb,uuid) to authenticated;

create or replace function public.my_sport_overview() returns jsonb
language plpgsql stable security definer set search_path='' set jit=off as $$
declare uid uuid:=auth.uid(); day date:=(now() at time zone 'America/Toronto')::date; result jsonb;
begin
 if uid is null or not public.app_active() then
  raise exception 'Accès refusé' using errcode='42501';
 end if;
 with events as materialized (
  select c.id,c.name,c.event_type,c.starts_on,c.ends_on,c.status,c.archived
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=uid and c.status<>'draft'
 ), classic as materialized (
  select * from events where event_type='challenge'
 ), programs as materialized (
  select * from events where event_type='program'
 ), acts as materialized (
  select a.challenge_id,a.rule_id,a.activity_date,a.quantity,r.label sport,r.unit,a.id, l.declaration_id
  from classic c join public.activities a on a.challenge_id=c.id and a.user_id=uid
  join public.rules r on r.id=a.rule_id and r.challenge_id=c.id
  left join event_private.activity_declaration_challenges l on l.activity_id=a.id and l.user_id=uid
  where a.activity_date<=day
 ), due as materialized (
  -- Same definition as training_private.results, with only this member's
  -- declaration. Future, cancelled and rest sessions never affect adherence.
  select s.challenge_id,s.session_date,s.sport,s.unit,a.quantity,s.target,s.id,l.declaration_id,
   least(1::numeric,coalesce(a.quantity,0)/s.target) progress
  from programs c join public.program_sessions s on s.challenge_id=c.id
  left join public.program_activities a on a.session_id=s.id and a.challenge_id=s.challenge_id and a.user_id=uid
  left join event_private.activity_declaration_programs l on l.session_id=s.id and l.user_id=uid
  where not s.is_rest and not s.cancelled and s.session_date<=day
 ), copies as materialized (
  select challenge_id,activity_date d,sport,unit,quantity,'challenge'::text kind,
   coalesce('batch:'||declaration_id::text,'activity:'||id::text) source_key from acts
  union all
  select challenge_id,session_date,sport,unit,quantity,'program',
   coalesce('batch:'||declaration_id::text,'session:'||id::text) from due where quantity is not null
 ), declarations as materialized (
  -- A later edit to one event remains independent; only copies still matching
  -- the physical quantity/date/sport/unit are deduplicated. Never merge legacy
  -- declarations using a heuristic based on distance and date alone.
  select d,min(sport) sport,min(unit) unit,quantity,
   case when bool_or(kind='challenge') and bool_or(kind='program') then 'shared'
        when bool_or(kind='challenge') then 'challenge' else 'program' end kind
  from copies group by source_key,d,lower(btrim(sport)),lower(btrim(unit)),quantity
 ), monthly_activity as (
  select date_trunc('month',d::timestamp)::date as "month",
   count(*) filter(where kind='challenge') activities,
   count(*) filter(where kind='program') declarations,
   count(*) filter(where kind='shared') shared,count(distinct d) active_days
  from declarations group by 1
 ), monthly_program as (
  select date_trunc('month',session_date::timestamp)::date as "month",
   count(*) planned,count(*) filter(where progress=1) completed,
   count(*) filter(where progress>0 and progress<1) partial,sum(progress) earned
  from due group by 1
 ), honors as materialized (
  select c.id challenge_id,c.name event_name,h.id,h.activity_date,h.label,h.scope,h.icon
  from classic c cross join lateral public.scoped_successes(c.id,uid) h
  where h.activity_date<=day
 ), monthly_honors as (
  select date_trunc('month',activity_date::timestamp)::date as "month",count(*) successes from honors group by 1
 ), months as (
  select "month" from monthly_activity union select "month" from monthly_program union select "month" from monthly_honors
 ), monthly as (
  select m."month",coalesce(a.activities,0) activities,coalesce(a.declarations,0) declarations,
   coalesce(a.shared,0) shared,coalesce(a.active_days,0) active_days,coalesce(p.planned,0) planned,
   coalesce(p.completed,0) completed,coalesce(p.partial,0) partial,coalesce(p.earned,0) earned,
   coalesce(h.successes,0) successes
  from months m left join monthly_activity a using("month")
  left join monthly_program p using("month") left join monthly_honors h using("month")
 ), sports as (
  -- Assign each physical activity to exactly one category, including shared.
  select date_trunc('month',d::timestamp)::date as "month",kind,
   min(btrim(sport)) sport,min(btrim(unit)) unit,count(*) declarations,sum(quantity) quantity
  from declarations group by 1,kind,lower(btrim(sport)),lower(btrim(unit))
 ), quantities as (
  select challenge_id,rule_id,date_trunc('week',activity_date::timestamp)::date wk,sum(quantity) q
  from acts group by 1,2,3
 ), scores as (
  select q.challenge_id,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,
   r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from quantities q join public.rules r on r.id=q.rule_id
  union all
  select c.id,b.points from classic c join public.bonus_claims b on b.challenge_id=c.id and b.user_id=uid
  union all
  select c.id,b.points from classic c cross join lateral public.scoped_group_bonus_days(c.id,uid,null) b
  union all
  select c.id,b.points from classic c cross join lateral public.scoped_automatic_bonus_days(c.id,uid,null) b
 ), event_scores as (select challenge_id,sum(points) points from scores group by 1),
 event_acts as (select challenge_id,count(*) activities from acts group by 1),
 event_honors as (select challenge_id,count(*) successes from honors group by 1),
 event_program as (
  select challenge_id,count(*) planned,count(*) filter(where progress=1) completed,
   count(*) filter(where progress>0 and progress<1) partial,sum(progress) earned
  from due group by 1
 ), event_stats as (
  select e.*,coalesce(a.activities,0) activities,
   case when e.event_type='challenge' then coalesce(s.points,0) end points,
   coalesce(h.successes,0) successes,coalesce(p.planned,0) planned,coalesce(p.completed,0) completed,
   coalesce(p.partial,0) partial,coalesce(p.earned,0) earned
  from events e left join event_acts a on a.challenge_id=e.id left join event_scores s on s.challenge_id=e.id
  left join event_honors h on h.challenge_id=e.id left join event_program p on p.challenge_id=e.id
 )
 select jsonb_build_object(
  'today',day,
  'months',coalesce((select jsonb_agg(to_jsonb(m) order by m."month") from monthly m),'[]'::jsonb),
  'sports',coalesce((select jsonb_agg(to_jsonb(s) order by s."month",s.kind,s.sport,s.unit) from sports s),'[]'::jsonb),
  'events',coalesce((select jsonb_agg(to_jsonb(e) order by e.starts_on desc,e.id) from event_stats e),'[]'::jsonb),
  'recent_successes',coalesce((select jsonb_agg(to_jsonb(h) order by h.activity_date desc,h.challenge_id,h.id)
   from (select * from honors order by activity_date desc,challenge_id,id limit 8) h),'[]'::jsonb)
 ) into result;
 return result;
end$$;

create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 91 $$;
notify pgrst,'reload schema';
commit;

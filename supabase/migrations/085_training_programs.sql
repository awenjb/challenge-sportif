-- 085: shared, scheduled training programs. Classic sporting points are unchanged.
begin;
alter table public.challenges add column if not exists event_type text not null default 'challenge' check(event_type in ('challenge','program'));
alter table public.challenges add column if not exists program_ranking_enabled boolean not null default true;

create table if not exists public.program_sessions (
 id uuid primary key default gen_random_uuid(),
 challenge_id uuid not null references public.challenges(id) on delete cascade,
 session_date date not null,
 starts_at time,
 title text not null check(length(btrim(title)) between 1 and 120),
 sport text not null default '' check(length(sport)<=100),
 unit text not null default '' check(length(unit)<=20),
 target numeric,
 description text not null default '' check(length(description)<=5000),
 intensity text not null default '' check(length(intensity)<=100),
 video_url text not null default '' check(length(video_url)<=500 and (video_url='' or video_url ~ '^https://[^[:space:]]+$')),
 is_rest boolean not null default false,
 cancelled boolean not null default false,
 unique(id,challenge_id),
 check((is_rest and sport='' and unit='' and target is null) or
       (not is_rest and length(btrim(sport))>0 and length(btrim(unit))>0 and target is not null and target>0 and target<=1000000))
);
create unique index if not exists program_session_identity on public.program_sessions
 (challenge_id,session_date,starts_at,lower(title),lower(sport)) nulls not distinct;
create index if not exists program_session_calendar on public.program_sessions(challenge_id,session_date);

-- One editable declaration per person and session: an activity cannot count twice.
-- The two composite FKs enforce the event boundary, including on account removal.
create table if not exists public.program_activities (
 challenge_id uuid not null,
 session_id uuid not null,
 user_id uuid not null,
 quantity numeric not null check(quantity>0 and quantity<=1000000),
 updated_at timestamptz not null default now(),
 primary key(session_id,user_id),
 foreign key(session_id,challenge_id) references public.program_sessions(id,challenge_id) on delete cascade,
 foreign key(challenge_id,user_id) references public.memberships(challenge_id,user_id) on delete cascade
);
create index if not exists program_activities_member on public.program_activities(challenge_id,user_id);
alter table public.program_sessions enable row level security;
alter table public.program_activities enable row level security;
revoke all on public.program_sessions,public.program_activities from public,anon,authenticated;

create schema if not exists training_private;
revoke all on schema training_private from public,anon,authenticated;

-- Lock the parent during changes, so coaches cannot change a session concurrently
-- with a participant's declaration. No program tables are exposed via PostgREST.
create or replace function training_private.manage(p_challenge uuid)
returns public.challenges language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and event_type='program' for update;
 if not found or c.archived or c.status='closed' then raise exception 'Programme non modifiable';end if;
 return c;
end$$;

create or replace function training_private.can_read(p_challenge uuid,p_manager boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and c.event_type='program' and
   (case when p_manager then public.can_manage_event(c.id) else c.status<>'draft' and exists(
     select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) end))
$$;

-- Date range and type are part of the program contract. This also protects
-- changes made through the pre-existing event settings RPC.
create or replace function training_private.validate_event()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.event_type is distinct from old.event_type then raise exception 'Le type d’événement est définitif';end if;
 if new.event_type='program' then
  if exists(select 1 from public.program_sessions s where s.challenge_id=new.id and (s.session_date<new.starts_on or s.session_date>new.ends_on))
    then raise exception 'Des séances se trouvent hors des nouvelles dates';end if;
  if old.status='draft' and new.status='published' and not exists(
    select 1 from public.program_sessions s where s.challenge_id=new.id and not s.is_rest and not s.cancelled)
    then raise exception 'Ajoute au moins une séance avant de publier';end if;
 end if;
 return new;
end$$;
drop trigger if exists program_event_contract on public.challenges;
create trigger program_event_contract before update on public.challenges for each row execute function training_private.validate_event();

create or replace function public.admin_create_program(p_name text,p_start date,p_end date,p_description text,p_mode text,p_ranking boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start
  or p_end-p_start>3660 or length(coalesce(p_description,''))>3000 or p_mode is null or p_mode not in ('public','private') or p_ranking is null
  then raise exception 'Configuration invalide';end if;
 insert into public.challenges(name,starts_on,ends_on,description,access_mode,outsider_preview,event_type,program_ranking_enabled)
 values(btrim(p_name),p_start,p_end,coalesce(p_description,''),p_mode,p_mode='public','program',p_ranking) returning id into new_id;
 if p_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id) on conflict do nothing;end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_program',new_id::text,jsonb_build_object('challenge_id',new_id));
 return new_id;
end$$;

create or replace function public.admin_program_set_status(p_challenge uuid,p_status text)
returns void language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not organizer_private.allowed(p_challenge,'closure') then raise exception 'Permission insuffisante' using errcode='42501';end if;
 c:=training_private.manage(p_challenge);
 if not ((c.status='draft' and p_status='published') or (c.status='published' and p_status='closed')) then raise exception 'Transition invalide';end if;
 update public.challenges set status=p_status where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'status',p_challenge::text,jsonb_build_object('challenge_id',p_challenge,'status',p_status));
end$$;

create or replace function public.admin_program_set_ranking(p_challenge uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_enabled is null then raise exception 'Option invalide';end if;
 update public.challenges set program_ranking_enabled=p_enabled where id=p_challenge and event_type='program';
 if not found then raise exception 'Programme introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'program_ranking',p_challenge::text,jsonb_build_object('challenge_id',p_challenge,'enabled',p_enabled));
end$$;

-- Atomic import and individual edits use the same path. An identical imported
-- row is skipped; a different row with the same identity is rejected. Existing
-- activities freeze the corresponding session and its original objective.
create or replace function public.admin_program_save_sessions(p_challenge uuid,p_rows jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; r jsonb; s public.program_sessions%rowtype; old_s public.program_sessions%rowtype;
 added integer:=0; edited integer:=0; skipped integer:=0; row_no integer:=0; existing_id uuid;
begin
 c:=training_private.manage(p_challenge);
 if p_rows is null or jsonb_typeof(p_rows)<>'array' then raise exception 'Liste invalide';end if;
 if jsonb_array_length(p_rows) not between 1 and 2000 then raise exception 'Import limité à 2 000 séances';end if;
 for r in select value from jsonb_array_elements(p_rows) loop
  row_no:=row_no+1;
  begin
   s.id:=nullif(r->>'id','')::uuid; s.challenge_id:=p_challenge;
   s.session_date:=(r->>'session_date')::date;
   s.starts_at:=nullif(r->>'starts_at','')::time;
   s.title:=btrim(coalesce(r->>'title',''));
   s.is_rest:=coalesce((r->>'is_rest')::boolean,false);
   s.cancelled:=coalesce((r->>'cancelled')::boolean,false);
   s.sport:=case when s.is_rest then '' else btrim(coalesce(r->>'sport','')) end;
   s.unit:=case when s.is_rest then '' else btrim(coalesce(r->>'unit','')) end;
   s.target:=case when s.is_rest then null else nullif(r->>'target','')::numeric end;
   s.description:=coalesce(r->>'description',''); s.intensity:=btrim(coalesce(r->>'intensity',''));
   s.video_url:=btrim(coalesce(r->>'video_url',''));
   if s.session_date is null or s.session_date not between c.starts_on and c.ends_on then raise exception 'Date hors du programme';end if;
   if s.id is not null then
    select * into old_s from public.program_sessions where id=s.id and challenge_id=p_challenge;
    if not found then raise exception 'Identifiant inconnu dans ce programme';end if;
   else
    select * into old_s from public.program_sessions where challenge_id=p_challenge and session_date=s.session_date
       and starts_at is not distinct from s.starts_at and lower(title)=lower(s.title) and lower(sport)=lower(s.sport);
   end if;
   existing_id:=old_s.id;
   if existing_id is not null then
    if row(old_s.session_date,old_s.starts_at,old_s.title,old_s.sport,old_s.unit,old_s.target,old_s.description,old_s.intensity,old_s.video_url,old_s.is_rest,old_s.cancelled)
       is not distinct from row(s.session_date,s.starts_at,s.title,s.sport,s.unit,s.target,s.description,s.intensity,s.video_url,s.is_rest,s.cancelled) then
      skipped:=skipped+1;continue;
    end if;
    if s.id is null then raise exception 'Séance similaire déjà présente; utilise son identifiant pour la modifier';end if;
    if exists(select 1 from public.program_activities a where a.session_id=s.id) then raise exception 'Séance déjà déclarée : modification refusée';end if;
    update public.program_sessions set session_date=s.session_date,starts_at=s.starts_at,title=s.title,sport=s.sport,unit=s.unit,target=s.target,
      description=s.description,intensity=s.intensity,video_url=s.video_url,is_rest=s.is_rest,cancelled=s.cancelled where id=s.id and challenge_id=p_challenge;
    edited:=edited+1;
   else
    insert into public.program_sessions(challenge_id,session_date,starts_at,title,sport,unit,target,description,intensity,video_url,is_rest,cancelled)
     values(p_challenge,s.session_date,s.starts_at,s.title,s.sport,s.unit,s.target,s.description,s.intensity,s.video_url,s.is_rest,s.cancelled);
    added:=added+1;
   end if;
  exception when others then raise exception 'Séance % : %',row_no,SQLERRM;
  end;
 end loop;
 if (select count(*) from public.program_sessions where challenge_id=p_challenge)>2000 then raise exception 'Programme limité à 2 000 séances';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_program_sessions',p_challenge::text,jsonb_build_object('challenge_id',p_challenge,'added',added,'edited',edited,'skipped',skipped));
 return jsonb_build_object('added',added,'edited',edited,'skipped',skipped);
end$$;

create or replace function public.admin_program_remove_session(p_challenge uuid,p_session uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform training_private.manage(p_challenge);
 if exists(select 1 from public.program_activities where challenge_id=p_challenge and session_id=p_session) then raise exception 'Séance déjà déclarée : suppression refusée';end if;
 delete from public.program_sessions where challenge_id=p_challenge and id=p_session;
 if not found then raise exception 'Séance introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'delete_program_session',p_session::text,jsonb_build_object('challenge_id',p_challenge));
end$$;

-- An enrolled member declares the actual quantity, not their own score.
create or replace function training_private.loggable(p_challenge uuid,p_session uuid)
returns public.program_sessions language plpgsql security definer set search_path='' as $$
declare s public.program_sessions%rowtype;
begin
 perform 1 from public.challenges where id=p_challenge and event_type='program' for share;
 if not found then raise exception 'Programme introuvable';end if;
 select * into s from public.program_sessions where challenge_id=p_challenge and id=p_session for share;
 if not found or s.is_rest or s.cancelled or not public.can_log(p_challenge,s.session_date)
 then raise exception 'Séance non déclarable' using errcode='42501';end if;
 return s;
end$$;
create or replace function public.program_log_activity(p_challenge uuid,p_session uuid,p_quantity numeric)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform training_private.loggable(p_challenge,p_session);
 if p_quantity is null or p_quantity<=0 or p_quantity>1000000 then raise exception 'Quantité invalide';end if;
 insert into public.program_activities(challenge_id,session_id,user_id,quantity)
 values(p_challenge,p_session,auth.uid(),p_quantity)
 on conflict(session_id,user_id) do update set quantity=excluded.quantity,updated_at=now();
end$$;
create or replace function public.program_delete_activity(p_challenge uuid,p_session uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform training_private.loggable(p_challenge,p_session);
 delete from public.program_activities where challenge_id=p_challenge and session_id=p_session and user_id=auth.uid();
end$$;

-- Denominator: the same non-cancelled, non-rest sessions scheduled through
-- Toronto's current date for everyone. Missing activities contribute zero.
-- No cross join of every participant with every session is necessary.
create or replace function training_private.results(p_challenge uuid)
returns table(user_id uuid,name text,planned integer,completed integer,partial integer,adherence numeric,rank bigint)
language sql stable security definer set search_path='' as $$
 with due as materialized (
  select id,target from public.program_sessions where challenge_id=p_challenge and not is_rest and not cancelled
   and session_date<=(now() at time zone 'America/Toronto')::date
 ), totals as (select count(*)::integer n from due),
 done as (
  select a.user_id,count(*) filter(where a.quantity>=d.target)::integer complete,
   count(*) filter(where a.quantity<d.target)::integer part,sum(least(1::numeric,a.quantity/d.target)) score
  from public.program_activities a join due d on d.id=a.session_id where a.challenge_id=p_challenge group by a.user_id
 ), scores as (
  select m.user_id,coalesce(m.display_name,p.display_name) name,t.n planned,coalesce(d.complete,0) completed,
   coalesce(d.part,0) partial,100*coalesce(d.score,0)/nullif(t.n,0) adherence
  from public.memberships m join public.profiles p on p.id=m.user_id cross join totals t
  left join done d on d.user_id=m.user_id where m.challenge_id=p_challenge and not p.suspended
 )
 select s.user_id,s.name,s.planned,s.completed,s.partial,round(s.adherence,2),
  case when s.adherence is not null then rank() over(order by s.adherence desc nulls last) end
 from scores s order by s.adherence desc nulls last,s.name,s.user_id
$$;

create or replace function public.program_read(p_challenge uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare enabled boolean;
begin
 if not training_private.can_read(p_challenge,false) then raise exception 'Accès refusé' using errcode='42501';end if;
 select program_ranking_enabled into enabled from public.challenges where id=p_challenge;
 return jsonb_build_object('today',(now() at time zone 'America/Toronto')::date,'ranking_enabled',enabled,
  'sessions',coalesce((select jsonb_agg(to_jsonb(s)||jsonb_build_object('quantity',a.quantity,'declared_at',a.updated_at) order by s.session_date,s.starts_at nulls last,s.id)
   from public.program_sessions s left join public.program_activities a on a.session_id=s.id and a.user_id=auth.uid()
   where s.challenge_id=p_challenge),'[]'::jsonb),
  'ranking',case when enabled then coalesce((select jsonb_agg(to_jsonb(x)) from training_private.results(p_challenge) x),'[]'::jsonb) else '[]'::jsonb end);
end$$;

create or replace function public.admin_program_read(p_challenge uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not training_private.can_read(p_challenge,true) then raise exception 'Accès refusé' using errcode='42501';end if;
 return jsonb_build_object('today',(now() at time zone 'America/Toronto')::date,
  'ranking_enabled',(select program_ranking_enabled from public.challenges where id=p_challenge),
  'sessions',coalesce((select jsonb_agg(to_jsonb(s)||jsonb_build_object('locked',exists(select 1 from public.program_activities a where a.session_id=s.id)) order by s.session_date,s.starts_at nulls last,s.id)
   from public.program_sessions s where s.challenge_id=p_challenge),'[]'::jsonb),
  'ranking',coalesce((select jsonb_agg(to_jsonb(x)) from training_private.results(p_challenge) x),'[]'::jsonb),
  'can_export',organizer_private.allowed(p_challenge,'exports'));
end$$;

create or replace function public.admin_program_export(p_challenge uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not training_private.can_read(p_challenge,true) or not organizer_private.allowed(p_challenge,'exports')
  then raise exception 'Permission insuffisante' using errcode='42501';end if;
 if (select count(*) from public.program_activities where challenge_id=p_challenge)>100000 then raise exception 'Export trop volumineux';end if;
 return public.admin_program_read(p_challenge)||jsonb_build_object('activities',coalesce(
  (select jsonb_agg(jsonb_build_object('session_id',a.session_id,'user_id',a.user_id,'quantity',a.quantity,'updated_at',a.updated_at))
   from public.program_activities a where a.challenge_id=p_challenge),'[]'::jsonb));
end$$;

-- Duplicate a schedule, never people or declarations.
create or replace function public.admin_duplicate_program(p_challenge uuid,p_name text,p_start date,p_end date)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and event_type='program' for share;
 if not found then raise exception 'Programme introuvable';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start or p_end-p_start>3660 then raise exception 'Nom ou période invalide';end if;
 insert into public.challenges(name,description,starts_on,ends_on,access_mode,listed,outsider_preview,registration_open,emblem,visual_theme,visual_style,motto,event_type,program_ranking_enabled)
 values(btrim(p_name),c.description,p_start,p_end,c.access_mode,c.listed,c.outsider_preview,c.registration_open,c.emblem,c.visual_theme,c.visual_style,c.motto,'program',c.program_ranking_enabled) returning id into new_id;
 if c.access_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id);end if;
 insert into public.program_sessions(challenge_id,session_date,starts_at,title,sport,unit,target,description,intensity,video_url,is_rest,cancelled)
 select new_id,p_start+(s.session_date-c.starts_on),s.starts_at,s.title,s.sport,s.unit,s.target,s.description,s.intensity,s.video_url,s.is_rest,s.cancelled
 from public.program_sessions s where s.challenge_id=p_challenge and p_start+(s.session_date-c.starts_on)<=p_end;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'duplicate_program',new_id::text,jsonb_build_object('challenge_id',p_challenge,'new_challenge_id',new_id));
 return new_id;
end$$;

-- Existing access rules remain the authority for listing and invitations.
create or replace function public.event_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'event_type',c.event_type,'program_ranking_enabled',c.program_ranking_enabled,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'has_regulation',(c.access_mode='public' and c.outsider_preview and exists(select 1 from public.event_regulations r where r.challenge_id=c.id)),'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'status',c.status,'participant_count',(select count(*) from public.memberships m where m.challenge_id=c.id)) order by c.starts_on,c.id),'[]'::jsonb)
 from public.challenges c where c.listed and not c.archived and c.status in ('published','closed')
$$;
create or replace function public.event_invitation_preview(p_event uuid,p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'name',c.name,'event_type',c.event_type,'program_ranking_enabled',c.program_ranking_enabled,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'has_regulation',((c.access_mode='private' or public.event_can_read(c.id)) and exists(select 1 from public.event_regulations r where r.challenge_id=c.id)),'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()),'max_team_size',c.max_team_size,'team_scoring',c.team_scoring,
 'preview_rules',case when c.access_mode='public' and c.outsider_preview and public.event_can_read(c.id) then coalesce((select jsonb_agg(jsonb_build_object('label',r.label,'unit',r.unit,'units_per_point',r.units_per_point,'full_rate_limit',r.full_rate_limit,'excess_rate',r.excess_rate) order by r.sort_order,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb) else '[]'::jsonb end)
 from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where public.app_active() and c.status='published' and not c.archived and
 (exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) or (c.registration_open and c.ends_on>=(now() at time zone 'America/Toronto')::date))
 and ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
$$;
create or replace function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',6,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name,'custom_display_name',m.display_name,'display_name',coalesce(m.display_name,p.display_name)) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'submitted_at',a.submitted_at,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'successes',(select coalesce(jsonb_agg(to_jsonb(h)||jsonb_build_object('challenge_id',m.challenge_id) order by h.activity_date,m.challenge_id,h.id),'[]'::jsonb) from public.memberships m cross join lateral public.scoped_successes(m.challenge_id,p.id) h where m.user_id=p.id),
 'reactions',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',r.challenge_id,'entry_id',r.entry_id,'reaction',r.reaction) order by r.challenge_id,r.entry_id),'[]'::jsonb) from public.feed_reactions r where r.user_id=p.id),
 'program_activities',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',a.challenge_id,'session_id',a.session_id,'session',s.title,'date',s.session_date,'sport',s.sport,'unit',s.unit,'target',s.target,'quantity',a.quantity,'updated_at',a.updated_at) order by s.session_date,s.id),'[]'::jsonb) from public.program_activities a join public.program_sessions s on s.id=a.session_id where a.user_id=p.id),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;
revoke all on all functions in schema training_private from public,anon,authenticated;
revoke all on function public.admin_create_program(text,date,date,text,text,boolean),
 public.admin_program_set_status(uuid,text),public.admin_program_set_ranking(uuid,boolean),
 public.admin_program_save_sessions(uuid,jsonb),public.admin_program_remove_session(uuid,uuid),
 public.program_log_activity(uuid,uuid,numeric),public.program_delete_activity(uuid,uuid),
 public.program_read(uuid),public.admin_program_read(uuid),public.admin_program_export(uuid),
 public.admin_duplicate_program(uuid,text,date,date) from public,anon,authenticated;
grant execute on function public.admin_create_program(text,date,date,text,text,boolean),
 public.admin_program_set_status(uuid,text),public.admin_program_set_ranking(uuid,boolean),
 public.admin_program_save_sessions(uuid,jsonb),public.admin_program_remove_session(uuid,uuid),
 public.program_log_activity(uuid,uuid,numeric),public.program_delete_activity(uuid,uuid),
 public.program_read(uuid),public.admin_program_read(uuid),public.admin_program_export(uuid),
 public.admin_duplicate_program(uuid,text,date,date) to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 85 $$;
notify pgrst,'reload schema';
commit;

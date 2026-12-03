-- 077: versioned template library, independent drafts, and event identity.
begin;
alter table public.challenges add column if not exists visual_theme text not null default 'original';
alter table public.challenges alter column visual_theme set default 'original';
alter table public.challenges add column if not exists visual_style text not null default 'standard';
alter table public.challenges drop constraint if exists challenges_visual_style_check;
alter table public.challenges add constraint challenges_visual_style_check check(visual_style in ('standard','signature','chrono','journal'));
alter table public.challenges add column if not exists motto text not null default '';
alter table public.challenges drop constraint if exists challenges_visual_theme_check;
alter table public.challenges add constraint challenges_visual_theme_check check(visual_theme in ('original','halloween','christmas','forest','ocean','volcano','aurora','eclipse','boreal','signature'));
alter table public.challenges drop constraint if exists challenges_motto_check;
alter table public.challenges add constraint challenges_motto_check check(length(motto)<=120);
create table if not exists public.event_templates(
 id uuid primary key default gen_random_uuid(),name text not null check(length(btrim(name)) between 1 and 100),
 description text not null default '' check(length(description)<=1000),configuration jsonb not null,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
alter table public.event_templates enable row level security;
revoke all on public.event_templates from public,anon,authenticated;
create or replace function public.admin_event_templates() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'description',t.description,'theme',t.configuration->'event'->>'visual_theme','style',coalesce(t.configuration->'event'->>'visual_style','standard'),'motto',t.configuration->'event'->>'motto','emblem',t.configuration->'event'->>'emblem','sport_count',jsonb_array_length(t.configuration->'rules'),'duration',(t.configuration->'event'->>'ends_on')::date-(t.configuration->'event'->>'starts_on')::date+1,'updated_at',t.updated_at) order by t.name,t.id) from public.event_templates t),'[]'::jsonb);
end$$;
create or replace function public.admin_save_event_template(p_challenge uuid,p_name text,p_description text,p_template uuid default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; snapshot jsonb; tid uuid;
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or length(coalesce(p_description,''))>1000 then raise exception 'Nom ou description invalide';end if;
 select * into c from public.challenges where id=p_challenge for share;
 if not found then raise exception 'Événement introuvable';end if;
 -- Explicit whitelist for event config. No source event ID, members, invites or QR tokens.
 select jsonb_build_object('event',jsonb_build_object('description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,'max_team_size',c.max_team_size,'team_scoring',c.team_scoring,'group_bonus_points',c.group_bonus_points,'group_bonus_min_members',c.group_bonus_min_members,'group_bonus_weekly_limit',c.group_bonus_weekly_limit,'group_bonus_featured',c.group_bonus_featured,'access_mode',c.access_mode,'listed',c.listed,'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto),
 'rules',coalesce((select jsonb_agg(to_jsonb(r)-'challenge_id' order by r.sort_order,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb),
 'automatic_bonuses',coalesce((select jsonb_agg(to_jsonb(b)-'challenge_id'-'created_at' order by b.id) from public.automatic_bonuses b where b.challenge_id=c.id),'[]'::jsonb),
 'bonus_events',coalesce((select jsonb_agg(to_jsonb(b)-'challenge_id'-'token'-'created_at' order by b.id) from public.bonus_events b where b.challenge_id=c.id),'[]'::jsonb),
 'event_successes',coalesce((select jsonb_agg(to_jsonb(b)-'challenge_id'-'created_at' order by b.sort_order,b.id) from public.event_successes b where b.challenge_id=c.id),'[]'::jsonb),
 'collective_bonuses',coalesce((select jsonb_agg(to_jsonb(b)-'challenge_id'-'created_at' order by b.id) from public.collective_bonuses b where b.challenge_id=c.id),'[]'::jsonb)) into snapshot;
 if p_template is null then insert into public.event_templates(name,description,configuration) values(btrim(p_name),coalesce(p_description,''),snapshot) returning id into tid;
 else update public.event_templates set name=btrim(p_name),description=coalesce(p_description,''),configuration=snapshot,updated_at=now() where id=p_template returning id into tid;
  if not found then raise exception 'Modèle introuvable';end if;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'save_event_template',tid::text,jsonb_build_object('challenge_id',p_challenge));
 return tid;
end$$;
create or replace function public.admin_delete_event_template(p_template uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 delete from public.event_templates where id=p_template;
 if not found then raise exception 'Modèle introuvable';end if;
 insert into public.admin_audit(actor,action,target) values(auth.uid(),'delete_event_template',p_template::text);
end$$;
drop function if exists public.admin_set_event_identity(uuid,text,text);
create or replace function public.admin_set_event_identity(p_challenge uuid,p_theme text,p_motto text,p_style text default 'standard') returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 update public.challenges set visual_theme=p_theme,visual_style=p_style,motto=btrim(coalesce(p_motto,'')) where id=p_challenge and not archived;
 if not found then raise exception 'Événement non modifiable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'event_identity',p_challenge::text,jsonb_build_object('challenge_id',p_challenge));
end$$;
drop function if exists public.admin_create_from_template(text,text,date,date,text,text,text,text,text,boolean,boolean,boolean,integer,text);
create or replace function public.admin_create_from_template(p_template text,p_name text,p_start date,p_end date,p_description text,p_theme text,p_motto text,p_emblem text,p_mode text,p_listed boolean,p_preview boolean,p_registration boolean,p_team_size integer,p_scoring text,p_style text default 'standard') returns uuid
language plpgsql security definer set search_path='' as $$
declare cfg jsonb; e jsonb; new_id uuid; new_rule uuid; b jsonb; ids jsonb:='{}'::jsonb; mapped jsonb; tbl text; col text; shifted_start date; shifted_end date; original_start date; original_end date; keep_sports text[]; sport_count integer;
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start or p_end-p_start>3660 or length(coalesce(p_description,''))>3000 or p_mode is null or p_mode not in ('public','private') or p_scoring is null or p_scoring not in ('sum','average') or (p_team_size is not null and p_team_size not between 1 and 10000) or p_listed is null or p_preview is null or p_registration is null then raise exception 'Configuration invalide';end if;
 if p_template in ('multisport','classic','sports-club','blank','endurance','fitness','team','discovery') then
  new_id:=public.admin_create_edition_v4(btrim(p_name),p_start,p_end,coalesce(p_description,''),case p_template when 'classic' then 'classic' when 'blank' then 'none' else 'balanced' end,p_template<>'blank',p_template<>'blank',p_template<>'blank',true,p_template<>'blank');
  -- Reuse the established scoring rates, then select sports for the themed drafts.
  -- Deletion triggers remove sport-specific rewards and remap multi-sport references.
  keep_sports:=case p_template
   when 'endurance' then array['Course','Natation','Marche','Vélo','Randonnée','Aviron','Kayak / canot','Ski de fond','Raquette','Patinage','Musculation','Étirements']
   when 'fitness' then array['Marche','Course','Natation','Vélo','Musculation','Entraînement en circuit','Corde à sauter','Push-ups','Squats','Fentes','Burpees','Planche','Danse','Pilates','Yoga','Étirements']
   else null end;
  if keep_sports is not null then
   delete from public.rules where challenge_id=new_id and not(label=any(keep_sports));
   select count(*) into sport_count from public.rules where challenge_id=new_id;
   delete from public.event_successes where challenge_id=new_id and criterion='diversity' and threshold>sport_count;
   delete from public.automatic_bonuses where challenge_id=new_id and criterion in ('weekly_diversity','daily_diversity','event_diversity') and threshold>sport_count;
   delete from public.collective_bonuses where challenge_id=new_id and criterion='diversity' and threshold>sport_count;
  end if;
  if p_template='fitness' then
   delete from public.automatic_bonuses where challenge_id=new_id and title='La régularité paie';
   insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,weekdays,frequency)
   select new_id,'La régularité paie','weekly_days',4,10,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily'
   where exists(select 1 from generate_series(0,p_end-p_start) g group by date_trunc('week',(p_start+g)::timestamp) having count(*)>=4);
  elsif p_template='team' then
   insert into public.collective_bonuses(challenge_id,title,description,criterion,threshold,points,starts_on,ends_on,frequency,participation_mode)
   values(new_id,'Ensemble sur le terrain','Chaque membre déclare deux activités de groupe dans la semaine.','group_activity',2,20,p_start,p_end,'weekly','all');
  elsif p_template='discovery' then
   insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,weekdays,frequency)
   values(new_id,'Curiosité sportive','weekly_diversity',5,15,p_start,p_end,array[1,2,3,4,5,6,7]::smallint[],'daily');
   insert into public.event_successes(challenge_id,title,description,scope,criterion,threshold,icon,starts_on,ends_on,frequency)
   values(new_id,'Grand explorateur','Pratiquer 12 sports différents pendant le challenge.','personal','diversity',12,'compass:gold',p_start,p_end,'once');
  end if;
 else
  select configuration into cfg from public.event_templates where id::text=p_template;
  if not found then raise exception 'Modèle introuvable';end if;
  e:=cfg->'event';original_start:=(e->>'starts_on')::date;original_end:=(e->>'ends_on')::date;
  insert into public.challenges(name,description,starts_on,ends_on,max_team_size,team_scoring,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit,group_bonus_featured)
  values(btrim(p_name),coalesce(p_description,''),p_start,p_end,p_team_size,p_scoring,(e->>'group_bonus_points')::numeric,(e->>'group_bonus_min_members')::integer,(e->>'group_bonus_weekly_limit')::integer,(e->>'group_bonus_featured')::boolean) returning id into new_id;
  for b in select value from jsonb_array_elements(cfg->'rules') loop
   new_rule:=gen_random_uuid();
   ids:=ids||jsonb_build_object(b->>'id',new_rule);
   insert into public.rules select (jsonb_populate_record(null::public.rules,b||jsonb_build_object('id',new_rule,'challenge_id',new_id))).*;
  end loop;
  foreach tbl in array array['automatic_bonuses','bonus_events','event_successes','collective_bonuses'] loop
   for b in select value from jsonb_array_elements(cfg->tbl) loop
    shifted_start:=greatest(p_start,p_start+((b->>'starts_on')::date-original_start));
    shifted_end:=case when (b->>'ends_on')::date=original_end then p_end else least(p_end,p_start+((b->>'ends_on')::date-original_start)) end;
    if shifted_start>shifted_end then continue;end if;
    b:=b||jsonb_build_object('id',gen_random_uuid(),'challenge_id',new_id,'starts_on',shifted_start,'ends_on',shifted_end,'created_at',now());
    if b ? 'rule_id' and b->>'rule_id' is not null then
     if not(ids ? (b->>'rule_id')) then raise exception 'Barème de récompense introuvable';end if;
     b:=b||jsonb_build_object('rule_id',ids->(b->>'rule_id'));
    end if;
    foreach col in array array['required_rule_ids','selected_rule_ids'] loop
     if b ? col then
      select coalesce(jsonb_agg(ids->v.id order by v.ord),'[]'::jsonb) into mapped from jsonb_array_elements_text(b->col) with ordinality v(id,ord);
      if exists(select 1 from jsonb_array_elements(mapped) x where x='null'::jsonb) then raise exception 'Barème de récompense introuvable';end if;
      b:=b||jsonb_build_object(col,mapped);
     end if;
    end loop;
    if tbl='bonus_events' then b:=b||jsonb_build_object('token',gen_random_uuid());end if;
    execute format('insert into public.%I select (jsonb_populate_record(null::public.%I,$1)).*',tbl,tbl) using b;
   end loop;
  end loop;
 end if;
 update public.challenges set visual_theme=p_theme,visual_style=p_style,motto=btrim(coalesce(p_motto,'')),emblem=p_emblem,max_team_size=p_team_size,team_scoring=p_scoring,access_mode=p_mode,listed=p_listed,outsider_preview=p_preview and p_mode='public',registration_open=p_registration where id=new_id and status='draft';
 if p_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id) on conflict do nothing;end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_from_template',new_id::text,jsonb_build_object('challenge_id',new_id,'template',p_template));
 return new_id;
end$$;
create or replace function public.admin_event_template_defaults(p_template uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.app_active() or not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 return (select configuration->'event' from public.event_templates where id=p_template);
end$$;
create or replace function public.admin_event_validation(p_challenge uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.challenges%rowtype; warnings jsonb:='[]'::jsonb; errors jsonb:='[]'::jsonb; n integer;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge;
 if not found then raise exception 'Événement introuvable';end if;
 select count(*) into n from public.rules where challenge_id=c.id;
 if n=0 then errors:=errors||jsonb_build_array('Ajoute au moins un barème avant publication.');end if;
 if c.ends_on<(now() at time zone 'America/Toronto')::date then warnings:=warnings||jsonb_build_array('La date de fin est déjà passée.');end if;
 if c.max_team_size is not null then
  warnings:=warnings||coalesce((select jsonb_agg('Succès « '||s.title||' » : taille d’équipe supérieure à la limite.' order by s.title) from public.event_successes s where s.challenge_id=c.id and s.enabled and s.criterion='team_size' and s.threshold>c.max_team_size),'[]'::jsonb);
  warnings:=warnings||coalesce((select jsonb_agg('Bonus « '||b.title||' » : taille d’équipe supérieure à la limite.' order by b.title) from public.collective_bonuses b where b.challenge_id=c.id and b.enabled and ((b.criterion='team_size' and b.threshold>c.max_team_size) or (b.participation_mode<>'all' and b.minimum_members>c.max_team_size))),'[]'::jsonb);
  if c.group_bonus_points>0 and c.group_bonus_min_members>c.max_team_size then warnings:=warnings||jsonb_build_array('Le bonus de groupe demande plus de membres que la taille maximale.');end if;
 end if;
 warnings:=warnings||coalesce((select jsonb_agg('Succès « '||s.title||' » : période hors des dates du challenge.' order by s.title) from public.event_successes s where s.challenge_id=c.id and s.enabled and (s.starts_on<c.starts_on or s.ends_on>c.ends_on)),'[]'::jsonb);
 warnings:=warnings||coalesce((select jsonb_agg('Bonus « '||b.title||' » : période hors des dates du challenge.' order by b.title) from (select title,starts_on,ends_on from public.automatic_bonuses where challenge_id=c.id and enabled union all select title,starts_on,ends_on from public.collective_bonuses where challenge_id=c.id and enabled union all select title,starts_on,ends_on from public.bonus_events where challenge_id=c.id and enabled) b where b.starts_on<c.starts_on or b.ends_on>c.ends_on),'[]'::jsonb);
 return jsonb_build_object('errors',errors,'warnings',warnings,'sports',n);
end$$;
create or replace function public.event_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'status',c.status,'participant_count',(select count(*) from public.memberships m where m.challenge_id=c.id)) order by c.starts_on,c.id),'[]'::jsonb)
 from public.challenges c where c.listed and not c.archived and c.status in ('published','closed')
$$;
create or replace function public.event_invitation_preview(p_event uuid,p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()),'max_team_size',c.max_team_size,'team_scoring',c.team_scoring,
 'preview_rules',case when c.access_mode='public' and c.outsider_preview and public.event_can_read(c.id) then coalesce((select jsonb_agg(jsonb_build_object('label',r.label,'unit',r.unit,'units_per_point',r.units_per_point,'full_rate_limit',r.full_rate_limit,'excess_rate',r.excess_rate) order by r.sort_order,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb) else '[]'::jsonb end)
 from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where public.app_active() and c.status='published' and not c.archived and
 (exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) or (c.registration_open and c.ends_on>=(now() at time zone 'America/Toronto')::date))
 and ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
$$;

-- Existing direct duplication retains the new visual identity as well.
create or replace function public.admin_duplicate_event(p_challenge uuid,p_name text,p_start date,p_end date) returns uuid
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid; new_rule uuid; r public.rules%rowtype;
  tbl text; b jsonb; col text; mapped jsonb; ids jsonb:='{}'::jsonb; shifted_start date; shifted_end date;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start then raise exception 'Nom ou période invalide';end if;
 select * into c from public.challenges where id=p_challenge for share;
 if not found then raise exception 'Événement introuvable';end if;
 insert into public.challenges(name,description,starts_on,ends_on,max_team_size,team_scoring,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit,group_bonus_featured,access_mode,listed,outsider_preview,registration_open,emblem,visual_theme,visual_style,motto)
 values(btrim(p_name),c.description,p_start,p_end,c.max_team_size,c.team_scoring,c.group_bonus_points,c.group_bonus_min_members,c.group_bonus_weekly_limit,c.group_bonus_featured,c.access_mode,c.listed,c.outsider_preview,c.registration_open,c.emblem,c.visual_theme,c.visual_style,c.motto)
 returning id into new_id;
 if c.access_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id);end if;
 for r in select * from public.rules where challenge_id=p_challenge order by sort_order,id loop
  new_rule:=gen_random_uuid();
  insert into public.rules select (jsonb_populate_record(null::public.rules,to_jsonb(r)||jsonb_build_object('id',new_rule,'challenge_id',new_id))).*;
  ids:=ids||jsonb_build_object(r.id::text,new_rule);
 end loop;
 foreach tbl in array array['automatic_bonuses','bonus_events','event_successes','collective_bonuses'] loop
  for b in execute format('select to_jsonb(x) from public.%I x where challenge_id=$1',tbl) using p_challenge loop
   shifted_start:=greatest(p_start,p_start+((b->>'starts_on')::date-c.starts_on));
   shifted_end:=case when (b->>'ends_on')::date=c.ends_on then p_end else least(p_end,p_start+((b->>'ends_on')::date-c.starts_on)) end;
   -- A shorter duplicate has no dates for rewards outside the new period.
   if shifted_start>shifted_end then continue;end if;
   b:=b||jsonb_build_object('id',gen_random_uuid(),'challenge_id',new_id,'starts_on',shifted_start,'ends_on',shifted_end);
   if b ? 'rule_id' and b->>'rule_id' is not null then
    if not (ids ? (b->>'rule_id')) then raise exception 'Barème de récompense introuvable';end if;
    b:=b||jsonb_build_object('rule_id',ids->(b->>'rule_id'));
   end if;
   foreach col in array array['required_rule_ids','selected_rule_ids'] loop
    if b ? col then
     select coalesce(jsonb_agg(ids->e.id order by e.ord),'[]'::jsonb) into mapped from jsonb_array_elements_text(b->col) with ordinality e(id,ord);
     if exists(select 1 from jsonb_array_elements(mapped) v where v='null'::jsonb) then raise exception 'Barème de récompense introuvable';end if;
     b:=b||jsonb_build_object(col,mapped);
    end if;
   end loop;
   if b ? 'token' then b:=b||jsonb_build_object('token',gen_random_uuid());end if;
   if b ? 'created_at' then b:=b||jsonb_build_object('created_at',now());end if;
   execute format('insert into public.%I select (jsonb_populate_record(null::public.%I,$1)).*',tbl,tbl) using b;
  end loop;
 end loop;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'duplicate_event',new_id::text,jsonb_build_object('challenge_id',p_challenge,'new_challenge_id',new_id));
 return new_id;
end$$;

revoke all on function public.admin_event_templates(),public.admin_save_event_template(uuid,text,text,uuid),public.admin_delete_event_template(uuid),public.admin_set_event_identity(uuid,text,text,text),public.admin_create_from_template(text,text,date,date,text,text,text,text,text,boolean,boolean,boolean,integer,text,text),public.admin_event_template_defaults(uuid),public.admin_event_validation(uuid) from public,anon,authenticated;
grant execute on function public.admin_event_templates(),public.admin_save_event_template(uuid,text,text,uuid),public.admin_delete_event_template(uuid),public.admin_set_event_identity(uuid,text,text,text),public.admin_create_from_template(text,text,date,date,text,text,text,text,text,boolean,boolean,boolean,integer,text,text),public.admin_event_template_defaults(uuid),public.admin_event_validation(uuid) to authenticated;
-- Distinguishes the final 077 contract from earlier development copies of 077.
create or replace function public.release_096_ready() returns boolean language sql stable security invoker set search_path='' as $$ select true $$;
revoke all on function public.release_096_ready() from public,anon,authenticated;
grant execute on function public.release_096_ready() to anon,authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 77 $$;
notify pgrst,'reload schema';
commit;

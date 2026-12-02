-- 037: scoped event moderators. Global roles remain separate.
begin;
create table public.event_moderators (
 challenge_id uuid not null references public.challenges(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 primary key(challenge_id,user_id)
);
create index event_moderators_user on public.event_moderators(user_id,challenge_id);
alter table public.event_moderators enable row level security;
revoke all on public.event_moderators from public,anon,authenticated;
create function public.can_manage_event(p_challenge uuid) returns boolean language sql stable security definer set search_path='' as $$
 select public.app_active() and (public.is_admin() or exists(select 1 from public.event_moderators m where m.challenge_id=p_challenge and m.user_id=auth.uid()))
$$;
create function public.my_management_access() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('is_admin',public.is_admin(),'event_ids',coalesce((select jsonb_agg(m.challenge_id order by m.challenge_id) from public.event_moderators m where m.user_id=auth.uid() and public.app_active()),'[]'::jsonb))
$$;
create function public.admin_moderator_events(p_user uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(m.challenge_id order by m.challenge_id),'[]'::jsonb) from public.event_moderators m where m.user_id=p_user);
end$$;
create function public.admin_set_moderator_events(p_user uuid,p_events uuid[]) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 lock table public.admins in share row exclusive mode;
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_user is null or p_events is null or array_position(p_events,null) is not null then raise exception 'Paramètres invalides';end if;
 perform 1 from public.profiles where id=p_user for update;
 if not found then raise exception 'Compte introuvable';end if;
 if cardinality(p_events)>0 and exists(select 1 from public.profiles where id=p_user and suspended) then raise exception 'Compte suspendu';end if;
 if cardinality(p_events)>0 and exists(select 1 from public.admins where user_id=p_user) then raise exception 'Ce compte dispose déjà des droits administrateur';end if;
 if exists(select 1 from unnest(p_events) e(id) where not exists(select 1 from public.challenges c where c.id=e.id)) then raise exception 'Édition introuvable';end if;
 delete from public.event_moderators where user_id=p_user and not(challenge_id=any(p_events));
 insert into public.event_moderators(challenge_id,user_id) select distinct e,p_user from unnest(p_events)e on conflict do nothing;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_moderator_events',p_user::text,jsonb_build_object('event_ids',p_events));
end$$;
revoke execute on function public.can_manage_event(uuid),public.my_management_access(),public.admin_moderator_events(uuid),public.admin_set_moderator_events(uuid,uuid[]) from public,anon,authenticated;
grant execute on function public.can_manage_event(uuid),public.my_management_access(),public.admin_moderator_events(uuid),public.admin_set_moderator_events(uuid,uuid[]) to authenticated;
drop policy challenge_read on public.challenges;
create policy challenge_read on public.challenges for select to authenticated using(status<>'draft' or public.can_manage_event(id));

create or replace function public.admin_snapshot(p_challenge uuid,p_week date) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select jsonb_build_object(
 'challenge',to_jsonb(c),
 'rules',(select coalesce(jsonb_agg(to_jsonb(r) order by r.sort_order,r.label),'[]') from public.rules r where r.challenge_id=c.id),
 'teams',(select coalesce(jsonb_agg(to_jsonb(t) order by t.name),'[]') from public.teams t where t.challenge_id=c.id),
 'members',(select coalesce(jsonb_agg(to_jsonb(m) order by m.display_name,m.user_id),'[]') from (select s.*,p.display_name,p.suspended from public.score_members(c.id,p_week) s join public.profiles p on p.id=s.user_id) m),
 'activity_count',(select count(*) from public.activities a where a.challenge_id=c.id),
 'individual',(select coalesce(jsonb_agg(to_jsonb(l)),'[]') from public.leaderboard(c.id,p_week,false) l),
 'team_ranks',(select coalesce(jsonb_agg(to_jsonb(l)),'[]') from public.leaderboard(c.id,p_week,true) l)
 ) into result from public.challenges c where c.id=p_challenge;
 if result is null then raise exception 'Édition introuvable';end if;
 return result;
end$$;
create or replace function public.admin_activities(p_challenge uuid,p_offset integer default 0,p_user uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb),'total',(select count(*) from public.activities a where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user))) from (select a.*,p.display_name,r.label,r.unit from public.activities a join public.profiles p on p.id=a.user_id join public.rules r on r.id=a.rule_id where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user) order by a.activity_date desc,a.id limit 50 offset greatest(coalesce(p_offset,0),0)) q);
end$$;
create or replace function public.admin_set_status(p_challenge uuid,p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 update public.challenges set status=p_status where id=p_challenge and not archived and ((status='draft' and p_status='published' and exists(select 1 from public.rules where challenge_id=p_challenge)) or (status='published' and p_status='closed'));
 if not found then raise exception 'Transition invalide ou aucun barème';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'status',p_challenge::text,jsonb_build_object('status',p_status));
end$$;
create or replace function public.admin_set_group_bonus(p_challenge uuid,p_points numeric,p_min_members integer)
returns void language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_points is null or p_min_members is null then raise exception 'Paramètres manquants';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for update;
 if not found then raise exception 'Édition clôturée ou introuvable';end if;
 if (p_points is distinct from c.group_bonus_points or p_min_members is distinct from c.group_bonus_min_members)
    and c.group_bonus_points>0 and exists(select 1 from public.activities a where a.challenge_id=p_challenge and cardinality(a.group_member_ids)>=c.group_bonus_min_members)
 then raise exception 'Bonus verrouillé : des activités admissibles au bonus existent déjà';end if;
 update public.challenges set group_bonus_points=p_points,group_bonus_min_members=p_min_members where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_group_bonus',p_challenge::text,jsonb_build_object('points',p_points,'min_members',p_min_members));
end$$;
create or replace function public.admin_configure_group_bonus(
  p_challenge uuid, p_points numeric, p_min_members integer, p_weekly_limit integer
)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.challenges%rowtype;
begin
  if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé'; end if;
  if p_points is null or p_min_members is null
     or p_weekly_limit is null or p_weekly_limit not between 1 and 7 then
    raise exception 'Paramètres invalides : limite de 1 à 7 jours par semaine';
  end if;
  select * into c from public.challenges
  where id = p_challenge and not archived and status in ('draft','published')
  for update;
  if not found then raise exception 'Édition clôturée ou introuvable'; end if;

  if p_points is distinct from c.group_bonus_points
     or p_min_members is distinct from c.group_bonus_min_members then
    perform public.admin_set_group_bonus(p_challenge,p_points,p_min_members);
  end if;

  if p_weekly_limit is distinct from c.group_bonus_weekly_limit then
    update public.challenges set group_bonus_weekly_limit = p_weekly_limit
    where id = p_challenge;
    insert into public.admin_audit(actor,action,target,detail)
    values (auth.uid(),'set_group_bonus_weekly_limit',p_challenge::text,
      jsonb_build_object('previous',c.group_bonus_weekly_limit,'limit',p_weekly_limit));
  end if;
end;
$$;
create or replace function public.admin_set_bonus_featured(
  p_challenge uuid, p_kind text, p_id uuid, p_featured boolean
)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé'; end if;
  if p_featured is null then raise exception 'Valeur manquante'; end if;
  perform 1 from public.challenges
    where id = p_challenge and not archived and status in ('draft','published')
    for no key update;
  if not found then raise exception 'Édition non modifiable'; end if;

  case p_kind
    when 'qr' then
      update public.bonus_events set featured = p_featured
      where id = p_id and challenge_id = p_challenge;
    when 'automatic' then
      update public.automatic_bonuses set featured = p_featured
      where id = p_id and challenge_id = p_challenge;
    when 'group' then
      update public.challenges set group_bonus_featured = p_featured
      where id = p_challenge and id = p_id;
    else raise exception 'Type de bonus inconnu';
  end case;
  if not found then raise exception 'Bonus introuvable dans cette édition'; end if;
  insert into public.admin_audit(actor,action,target,detail)
  values (auth.uid(),'set_bonus_featured',p_id::text,
    jsonb_build_object('challenge_id',p_challenge,'kind',p_kind,'featured',p_featured));
end;
$$;
create or replace function public.admin_create_bonus(p_challenge uuid,p_title text,p_description text,p_points numeric,p_start date,p_end date) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 insert into public.bonus_events(challenge_id,title,description,points,starts_on,ends_on) values(p_challenge,btrim(p_title),coalesce(p_description,''),p_points,p_start,p_end) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'title',p_title,'points',p_points));
 return new_id;
end$$;
create or replace function public.admin_bonus_list(p_challenge uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('claim_count',(select count(*) from public.bonus_claims b where b.event_id=e.id)) order by e.created_at desc),'[]'::jsonb) from public.bonus_events e where e.challenge_id=p_challenge);
end$$;
create or replace function public.admin_create_automatic_bonus(p_challenge uuid,p_title text,p_rule uuid,p_min_quantity numeric,p_points numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 insert into public.automatic_bonuses(challenge_id,title,rule_id,min_quantity,points,starts_on,ends_on,weekdays,frequency)
 values(p_challenge,btrim(p_title),p_rule,p_min_quantity,p_points,p_start,p_end,p_weekdays,p_frequency) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_automatic_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'title',p_title,'points',p_points));
 return new_id;
end$$;
create or replace function public.admin_create_progress_bonus(p_challenge uuid,p_title text,p_criterion text,p_threshold numeric,p_points numeric,p_start date,p_end date,p_frequency text)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;new_id uuid;
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'La période doit être comprise dans les dates du challenge';end if;
 if p_criterion is null or p_criterion not in ('weekly_days','streak','team_points') then raise exception 'Critère inconnu';end if;
 insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency)
 values(p_challenge,btrim(p_title),p_criterion,p_threshold,p_points,p_start,p_end,p_frequency) returning id into new_id;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'create_progress_bonus',new_id::text,jsonb_build_object('challenge_id',p_challenge,'criterion',p_criterion,'threshold',p_threshold));
 return new_id;
end$$;
create or replace function public.admin_set_team_bonus_progress(p_challenge uuid,p_bonus uuid,p_visible boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_visible is null then raise exception 'Valeur manquante';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for no key update;
 if not found then raise exception 'Édition non modifiable';end if;
 update public.automatic_bonuses set show_team_progress=p_visible
 where challenge_id=p_challenge and id=p_bonus and criterion='team_points';
 if not found then raise exception 'Bonus collectif introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail)
 values(auth.uid(),'set_team_bonus_progress',p_bonus::text,jsonb_build_object('challenge_id',p_challenge,'visible',p_visible));
end$$;
create or replace function public.admin_set_profile_bonus_progress(p_challenge uuid,p_bonus uuid,p_visible boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé';end if;
 if p_visible is null then raise exception 'Valeur manquante';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for no key update;
 if not found then raise exception 'Édition non modifiable';end if;
 update public.automatic_bonuses set show_profile_progress=p_visible
 where challenge_id=p_challenge and id=p_bonus and criterion='streak';
 if not found then raise exception 'Bonus de série introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail)
 values(auth.uid(),'set_profile_bonus_progress',p_bonus::text,jsonb_build_object('challenge_id',p_challenge,'visible',p_visible));
end$$;
create or replace function public.admin_set_bonus_enabled(p_event uuid,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.bonus_events b where b.id=p_event and public.can_manage_event(b.challenge_id)) then raise exception 'Accès refusé';end if;
 update public.bonus_events e set enabled=p_enabled where e.id=p_event and exists(select 1 from public.challenges c where c.id=e.challenge_id and not c.archived and c.status in ('draft','published'));
 if not found then raise exception 'Bonus ou édition non modifiable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_bonus_enabled',p_event::text,jsonb_build_object('enabled',p_enabled));
end$$;
create or replace function public.admin_set_automatic_bonus_enabled(p_bonus uuid,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.automatic_bonuses b where b.id=p_bonus and public.can_manage_event(b.challenge_id)) then raise exception 'Accès refusé';end if;
 update public.automatic_bonuses b set enabled=p_enabled where b.id=p_bonus and exists(select 1 from public.challenges c where c.id=b.challenge_id and not c.archived and c.status in ('draft','published'));
 if not found then raise exception 'Bonus ou édition non modifiable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_automatic_bonus_enabled',p_bonus::text,jsonb_build_object('enabled',p_enabled));
end$$;
create or replace function public.admin_action(p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cid uuid; uid uuid; tid uuid; rid uuid; aid uuid; new_id uuid; c public.challenges%rowtype; olda public.activities%rowtype; target text; nm text; dt date; cap integer; flag boolean; affected integer;
begin
 -- Global-only actions are never delegated, even with a valid event ID.
 if not public.is_admin() then
   if p_action is null or p_action not in ('edit_challenge','archive','unarchive','save_rule','delete_rule','rename_team','delete_team','transfer_member','correct_activity','delete_activity') then raise exception 'Accès refusé';end if;
   if not public.can_manage_event((p_data->>'challenge_id')::uuid) then raise exception 'Accès refusé';end if;
 end if;
 if p_action in ('set_role','suspend') then
  uid:=(p_data->>'user_id')::uuid;flag:=(p_data->>'value')::boolean;
  if flag is null or uid is null then raise exception 'Paramètres invalides';end if;
  lock table public.admins in share row exclusive mode;
  if not public.is_admin() then raise exception 'Accès refusé';end if;
  if not exists(select 1 from public.profiles where id=uid) then raise exception 'Compte introuvable';end if;
  if uid=auth.uid() then raise exception 'Impossible de modifier son propre rôle ou état';end if;
  if p_action='set_role' then
   if flag then
    if exists(select 1 from public.profiles where id=uid and suspended) then raise exception 'Réactiver le compte avant promotion';end if;
    insert into public.admins values(uid) on conflict do nothing;
    delete from public.event_moderators where user_id=uid;
   else delete from public.admins where user_id=uid;end if;
  else
   if flag and exists(select 1 from public.admins where user_id=uid) then raise exception 'Retirer le rôle administrateur avant suspension';end if;
   update public.profiles set suspended=flag where id=uid;
  end if;
  target:=uid::text;
 else
  cid:=(p_data->>'challenge_id')::uuid;
  select * into c from public.challenges where id=cid for update;
  if not found then raise exception 'Édition introuvable';end if;
  target:=cid::text;
  if c.archived and p_action not in ('duplicate','delete_challenge','unarchive') then raise exception 'Édition archivée, lecture seule';end if;
  case p_action
  when 'edit_challenge' then
   nm:=trim(p_data->>'name');
   if c.status='draft' then
    update public.challenges set name=nm,description=coalesce(p_data->>'description',c.description),starts_on=(p_data->>'starts_on')::date,ends_on=(p_data->>'ends_on')::date,max_team_size=(p_data->>'max_team_size')::integer,team_scoring=p_data->>'team_scoring' where id=cid;
   else
    update public.challenges set name=nm,description=coalesce(p_data->>'description',c.description) where id=cid;
   end if;
  when 'duplicate' then
   insert into public.challenges(name,starts_on,ends_on,max_team_size,team_scoring,description,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit) values(trim(p_data->>'name'),(p_data->>'starts_on')::date,(p_data->>'ends_on')::date,c.max_team_size,c.team_scoring,coalesce(p_data->>'description',c.description),c.group_bonus_points,c.group_bonus_min_members,c.group_bonus_weekly_limit) returning id into new_id;
   insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order,second_rate_limit,final_rate,weekly_points_cap,rounding) select new_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order,second_rate_limit,final_rate,weekly_points_cap,rounding from public.rules where challenge_id=cid;
  when 'archive' then
   if c.status='draft' then raise exception 'Supprimer ou publier le brouillon';end if;
   update public.challenges set archived=true,status='closed' where id=cid;
  when 'unarchive' then
   update public.challenges set archived=false where id=cid;
  when 'delete_challenge' then
   if c.status<>'draft' and not c.archived then raise exception 'Archiver avant suppression';end if;
   if p_data->>'confirm_name' is distinct from c.name then raise exception 'Nom de confirmation incorrect';end if;
   -- Explicit administrator deletion only. Remove dependents in FK-safe order.
   delete from public.activities where challenge_id=cid;
   delete from public.memberships where challenge_id=cid;
   delete from public.teams where challenge_id=cid;
   delete from public.rules where challenge_id=cid;
   delete from public.challenges where id=cid;
  when 'save_rule' then
   if c.status<>'draft' then raise exception 'Barèmes verrouillés';end if;
   rid:=(p_data->>'rule_id')::uuid;
   nm:=trim(p_data->>'label');
   if nm is null or length(nm) not between 1 and 100 or coalesce(length(trim(p_data->>'unit')),0) not between 1 and 20 then raise exception 'Libellé ou unité invalide';end if;
   if exists(select 1 from public.rules where challenge_id=cid and lower(label)=lower(nm) and id is distinct from rid) then raise exception 'Catégorie déjà présente';end if;
   if rid is null then
    insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values(cid,nm,trim(p_data->>'unit'),(p_data->>'units_per_point')::numeric,(p_data->>'full_rate_limit')::numeric,(p_data->>'excess_rate')::numeric,(select coalesce(max(sort_order),0)+1 from public.rules where challenge_id=cid)) returning id into new_id;
    rid:=new_id;
   else
    update public.rules set label=nm,unit=trim(p_data->>'unit'),units_per_point=(p_data->>'units_per_point')::numeric,full_rate_limit=(p_data->>'full_rate_limit')::numeric,excess_rate=(p_data->>'excess_rate')::numeric,second_rate_limit=case when p_data ? 'second_rate_limit' then (p_data->>'second_rate_limit')::numeric else second_rate_limit end,final_rate=case when p_data ? 'second_rate_limit' then (p_data->>'final_rate')::numeric else final_rate end,weekly_points_cap=case when p_data ? 'second_rate_limit' then (p_data->>'weekly_points_cap')::numeric else weekly_points_cap end,rounding=case when p_data ? 'second_rate_limit' then p_data->>'rounding' else rounding end where id=rid and challenge_id=cid;
    if not found then raise exception 'Barème introuvable';end if;
   end if;
   if p_data ? 'second_rate_limit' then
    update public.rules set second_rate_limit=(p_data->>'second_rate_limit')::numeric,final_rate=(p_data->>'final_rate')::numeric,weekly_points_cap=(p_data->>'weekly_points_cap')::numeric,rounding=p_data->>'rounding' where id=rid and challenge_id=cid;
   end if;
  when 'delete_rule' then
   if c.status<>'draft' then raise exception 'Barèmes verrouillés';end if;
   delete from public.rules where id=(p_data->>'rule_id')::uuid and challenge_id=cid;
   if not found then raise exception 'Barème introuvable';end if;
  when 'rename_team' then
   update public.teams set name=trim(p_data->>'name') where id=(p_data->>'team_id')::uuid and challenge_id=cid;
   if not found then raise exception 'Équipe introuvable';end if;
  when 'delete_team' then
   tid:=(p_data->>'team_id')::uuid;
   perform 1 from public.teams where id=tid and challenge_id=cid for update;
   if not found then raise exception 'Équipe introuvable';end if;
   if exists(select 1 from public.memberships where team_id=tid) then raise exception 'Transférer les membres avant suppression';end if;
   delete from public.teams where id=tid;
  when 'transfer_member' then
   if c.status<>'published' then raise exception 'Transfert réservé aux éditions ouvertes';end if;
   uid:=(p_data->>'user_id')::uuid;tid:=(p_data->>'team_id')::uuid;
   update public.memberships set team_id=tid where challenge_id=cid and user_id=uid;
   if not found then raise exception 'Membre introuvable';end if;
  when 'correct_activity','delete_activity' then
   aid:=(p_data->>'activity_id')::uuid;
   select * into olda from public.activities where id=aid and challenge_id=cid for update;
   if not found then raise exception 'Activité introuvable';end if;
   if p_action='delete_activity' then delete from public.activities where id=aid;
   else
    dt:=(p_data->>'activity_date')::date;
    if dt is null or dt not between c.starts_on and c.ends_on or dt>(now() at time zone 'America/Toronto')::date then raise exception 'Date invalide';end if;
    update public.activities set activity_date=dt,rule_id=(p_data->>'rule_id')::uuid,quantity=(p_data->>'quantity')::numeric where id=aid;
   end if;
   target:=aid::text;
   p_data:=p_data||jsonb_build_object('before',to_jsonb(olda));
  else raise exception 'Action inconnue';
  end case;
 end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),p_action,target,p_data);
 return jsonb_build_object('id',new_id);
end$$;
create or replace function public.automatic_bonus_rules(p_challenge uuid,p_include_earned boolean) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (select c.id from public.challenges c where c.id=p_challenge and public.app_active() and (c.status<>'draft' or public.can_manage_event(p_challenge))),
 team_rows as materialized (select a.* from allowed x cross join lateral public.scoped_automatic_bonus_days(x.id,auth.uid(),null) a join public.automatic_bonuses b on b.id=a.bonus_id and b.criterion='team_points' where p_include_earned and a.user_id=auth.uid() and exists(select 1 from public.automatic_bonuses t where t.challenge_id=x.id and t.enabled and t.criterion='team_points'))
 select coalesce(jsonb_agg(to_jsonb(b)||jsonb_build_object('sport',r.label,'unit',r.unit,'earned_team_rows',case when b.criterion='team_points' then (select coalesce(jsonb_agg(jsonb_build_object('id',t.bonus_id::text||'-'||t.activity_date::text,'activity_date',t.activity_date,'title',t.title,'points',t.points) order by t.activity_date),'[]'::jsonb) from team_rows t where t.bonus_id=b.id) else '[]'::jsonb end) order by b.starts_on,b.title,b.id),'[]'::jsonb)
 from public.automatic_bonuses b join public.challenges c on c.id=b.challenge_id left join public.rules r on r.id=b.rule_id
 where b.challenge_id=p_challenge and public.app_active() and (c.status<>'draft' or public.can_manage_event(p_challenge)) and (b.enabled or public.can_manage_event(p_challenge))
$$;
create or replace function public.leaderboard(p_challenge uuid,p_week date,p_teams boolean) returns table(name text,points numeric,weekly_points numeric) language sql stable security definer set search_path='' as $$
 with totals as(select * from public.score_members(p_challenge,p_week)),
 ranked as(
 select p.display_name n,t.points pts,t.weekly_points wp from totals t join public.profiles p on p.id=t.user_id where not p_teams
 union all
 select tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end
 from totals t join public.teams tm on tm.id=t.team_id join public.challenges c on c.id=tm.challenge_id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select n,pts,wp from ranked where public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and (c.status<>'draft' or public.can_manage_event(p_challenge))) order by pts desc,n
$$;
create or replace function public.admin_accounts(p_search text default '',p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb),'total',(select count(*) from public.profiles p join auth.users u on u.id=p.id where p.display_name ilike '%'||coalesce(p_search,'')||'%' or u.email ilike '%'||coalesce(p_search,'')||'%')) into result
 from (select p.id,p.display_name,u.email,u.created_at,u.last_sign_in_at,p.suspended,exists(select 1 from public.admins a where a.user_id=p.id) is_admin,(select count(*) from public.event_moderators m where m.user_id=p.id) moderated_events from public.profiles p join auth.users u on u.id=p.id where p.display_name ilike '%'||coalesce(p_search,'')||'%' or u.email ilike '%'||coalesce(p_search,'')||'%' order by p.display_name,p.id limit 50 offset greatest(coalesce(p_offset,0),0)) q;
 return result;
end$$;
notify pgrst,'reload schema';
commit;

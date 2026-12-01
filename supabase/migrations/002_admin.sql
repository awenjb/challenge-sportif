-- 002: administration. Apply once AFTER schema.sql, first on DEV.
-- Existing rows are preserved; explicit admin actions can change/delete data.
begin;
alter table public.profiles add column suspended boolean not null default false;
-- Repair accounts created before schema initialization; keep existing profile values.
insert into public.profiles(id,display_name)
select id,left(coalesce(nullif(trim(raw_user_meta_data->>'display_name'),''),'Participant'),60)
from auth.users on conflict(id) do nothing;
create or replace function public.new_profile() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,display_name) values(new.id,left(coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'),''),'Participant'),60)) on conflict(id) do nothing;
 return new;
end$$;
alter table public.challenges add column archived boolean not null default false,
 add column max_team_size integer check(max_team_size between 1 and 10000),
 add column team_scoring text not null default 'sum' check(team_scoring in ('sum','average'));
create table public.admin_audit (
 id bigint generated always as identity primary key, at timestamptz not null default now(),
 actor uuid not null, action text not null, target text, detail jsonb not null default '{}'::jsonb
);
alter table public.admin_audit enable row level security;
revoke all on public.admin_audit from public,anon,authenticated;
create index memberships_team_idx on public.memberships(team_id);
create function public.app_active() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles where id=auth.uid() and not suspended)
$$;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path='' as $$
 select public.app_active() and exists(select 1 from public.admins where user_id=auth.uid())
$$;
-- Suspension is application-level: a user may authenticate but cannot read challenge data or mutate it.
create policy active_challenges on public.challenges as restrictive for select to authenticated using(public.app_active());
create policy active_rules on public.rules as restrictive for select to authenticated using(public.app_active());
create policy active_memberships on public.memberships as restrictive for select to authenticated using(public.app_active());
create policy active_activities on public.activities as restrictive for select to authenticated using(public.app_active());
create or replace function public.can_log(p_challenge uuid,p_date date) returns boolean language sql stable security definer set search_path='' as $$
 select public.app_active() and exists(select 1 from public.challenges c join public.memberships m on m.challenge_id=c.id where c.id=p_challenge and m.user_id=auth.uid() and c.status='published' and not c.archived and p_date between c.starts_on and c.ends_on and p_date<=(now() at time zone 'America/Toronto')::date)
$$;
create or replace function public.enroll(p_challenge uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.app_active() or not exists(select 1 from public.challenges where id=p_challenge and status='published' and not archived and ends_on>=(now() at time zone 'America/Toronto')::date) then raise exception 'Inscription fermée ou compte suspendu';end if;
 insert into public.memberships(challenge_id,user_id) values(p_challenge,auth.uid()) on conflict do nothing;
end$$;
-- Serialize team assignment on the target team row to prevent concurrent joins exceeding the cap.
create function public.check_team_capacity() returns trigger language plpgsql security definer set search_path='' as $$
declare cap integer; n bigint;
begin
 if new.team_id is null then return new;end if;
 if tg_op='UPDATE' then if new.team_id is not distinct from old.team_id then return new;end if;end if;
 perform 1 from public.teams where id=new.team_id and challenge_id=new.challenge_id for update;
 if not found then raise exception 'Équipe invalide';end if;
 select max_team_size into cap from public.challenges where id=new.challenge_id;
 if cap is not null then
  select count(*) into n from public.memberships where team_id=new.team_id;
  if n>=cap then raise exception 'Équipe complète';end if;
 end if;
 return new;
end$$;
create trigger team_capacity before insert or update of team_id on public.memberships for each row execute function public.check_team_capacity();
create or replace function public.create_team(p_challenge uuid,p_name text) returns void language plpgsql security definer set search_path='' as $$
declare t uuid;
begin
 if not public.app_active() then raise exception 'Compte suspendu';end if;
 perform 1 from public.memberships m join public.challenges c on c.id=m.challenge_id where m.challenge_id=p_challenge and m.user_id=auth.uid() and m.team_id is null and c.status='published' and not c.archived and c.ends_on>=(now() at time zone 'America/Toronto')::date for update of m;
 if not found then raise exception 'Équipe non modifiable';end if;
 insert into public.teams(challenge_id,name) values(p_challenge,trim(p_name)) returning id into t;
 update public.memberships set team_id=t where challenge_id=p_challenge and user_id=auth.uid();
end$$;
create or replace function public.join_team(p_challenge uuid,p_code text) returns void language plpgsql security definer set search_path='' as $$
declare t uuid;
begin
 if not public.app_active() then raise exception 'Compte suspendu';end if;
 select id into t from public.teams where challenge_id=p_challenge and invite_code=lower(trim(p_code));
 if t is null then raise exception 'Code invalide';end if;
 update public.memberships m set team_id=t where m.challenge_id=p_challenge and m.user_id=auth.uid() and m.team_id is null and exists(select 1 from public.challenges c where c.id=p_challenge and c.status='published' and not c.archived and c.ends_on>=(now() at time zone 'America/Toronto')::date);
 if not found then raise exception 'Équipe non modifiable';end if;
end$$;
create or replace function public.my_team(p_challenge uuid) returns table(id uuid,name text,invite_code text,members bigint) language sql stable security definer set search_path='' as $$
 select t.id,t.name,t.invite_code,(select count(*) from public.memberships m2 where m2.team_id=t.id) from public.teams t join public.memberships m on m.team_id=t.id where public.app_active() and m.user_id=auth.uid() and t.challenge_id=p_challenge
$$;
-- Shared official score calculation for leaderboard and administrator statistics.
create function public.score_members(p_challenge uuid,p_week date) returns table(user_id uuid,team_id uuid,points numeric,weekly_points numeric)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q from public.activities a where a.challenge_id=p_challenge group by 1,2,3
 ),scores as (
 select q.user_id,q.wk,(least(q.q,coalesce(r.full_rate_limit,q.q))+greatest(q.q-coalesce(r.full_rate_limit,q.q),0)*r.excess_rate)/r.units_per_point pts from quantities q join public.rules r on r.id=q.rule_id
 )
 select m.user_id,m.team_id,coalesce(sum(s.pts),0),coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
$$;
create or replace function public.leaderboard(p_challenge uuid,p_week date,p_teams boolean) returns table(name text,points numeric,weekly_points numeric) language sql stable security definer set search_path='' as $$
 with totals as(select * from public.score_members(p_challenge,p_week)),
 ranked as(
 select p.display_name n,t.points pts,t.weekly_points wp from totals t join public.profiles p on p.id=t.user_id where not p_teams
 union all
 select tm.name,case when c.team_scoring='average' then avg(t.points) else sum(t.points) end,case when c.team_scoring='average' then avg(t.weekly_points) else sum(t.weekly_points) end
 from totals t join public.teams tm on tm.id=t.team_id join public.challenges c on c.id=tm.challenge_id where p_teams group by tm.id,tm.name,c.team_scoring
 )
 select n,pts,wp from ranked where public.app_active() and exists(select 1 from public.challenges c where c.id=p_challenge and (c.status<>'draft' or public.is_admin())) order by pts desc,n
$$;
create or replace function public.admin_set_status(p_challenge uuid,p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 update public.challenges set status=p_status where id=p_challenge and not archived and ((status='draft' and p_status='published' and exists(select 1 from public.rules where challenge_id=p_challenge)) or (status='published' and p_status='closed'));
 if not found then raise exception 'Transition invalide ou aucun barème';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'status',p_challenge::text,jsonb_build_object('status',p_status));
end$$;
-- Admin-only paginated activity/account reads. Emails never exposed to ordinary users.
create function public.admin_accounts(p_search text default '',p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb),'total',(select count(*) from public.profiles p join auth.users u on u.id=p.id where p.display_name ilike '%'||coalesce(p_search,'')||'%' or u.email ilike '%'||coalesce(p_search,'')||'%')) into result
 from (select p.id,p.display_name,u.email,u.created_at,u.last_sign_in_at,p.suspended,exists(select 1 from public.admins a where a.user_id=p.id) is_admin from public.profiles p join auth.users u on u.id=p.id where p.display_name ilike '%'||coalesce(p_search,'')||'%' or u.email ilike '%'||coalesce(p_search,'')||'%' order by p.display_name,p.id limit 50 offset greatest(coalesce(p_offset,0),0)) q;
 return result;
end$$;
create function public.admin_snapshot(p_challenge uuid,p_week date) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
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
create function public.admin_activities(p_challenge uuid,p_offset integer default 0,p_user uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 return (select jsonb_build_object('rows',coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb),'total',(select count(*) from public.activities a where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user))) from (select a.*,p.display_name,r.label,r.unit from public.activities a join public.profiles p on p.id=a.user_id join public.rules r on r.id=a.rule_id where a.challenge_id=p_challenge and (p_user is null or a.user_id=p_user) order by a.activity_date desc,a.id limit 50 offset greatest(coalesce(p_offset,0),0)) q);
end$$;
create function public.admin_audit_recent() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(to_jsonb(q)),'[]'::jsonb) from (select * from public.admin_audit order by id desc limit 100) q);
end$$;
-- Explicit allowlist of privileged mutations. No dynamic SQL.
create function public.admin_action(p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare cid uuid; uid uuid; tid uuid; rid uuid; aid uuid; new_id uuid; c public.challenges%rowtype; olda public.activities%rowtype; target text; nm text; dt date; cap integer; flag boolean; affected integer;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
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
    update public.challenges set name=nm,starts_on=(p_data->>'starts_on')::date,ends_on=(p_data->>'ends_on')::date,max_team_size=(p_data->>'max_team_size')::integer,team_scoring=p_data->>'team_scoring' where id=cid;
   else
    update public.challenges set name=nm where id=cid;
   end if;
  when 'duplicate' then
   insert into public.challenges(name,starts_on,ends_on,max_team_size,team_scoring) values(trim(p_data->>'name'),(p_data->>'starts_on')::date,(p_data->>'ends_on')::date,c.max_team_size,c.team_scoring) returning id into new_id;
   insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) select new_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order from public.rules where challenge_id=cid;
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
   else
    update public.rules set label=nm,unit=trim(p_data->>'unit'),units_per_point=(p_data->>'units_per_point')::numeric,full_rate_limit=(p_data->>'full_rate_limit')::numeric,excess_rate=(p_data->>'excess_rate')::numeric where id=rid and challenge_id=cid;
    if not found then raise exception 'Barème introuvable';end if;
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
revoke execute on function public.app_active(),public.check_team_capacity(),public.score_members(uuid,date),public.admin_accounts(text,integer),public.admin_snapshot(uuid,date),public.admin_activities(uuid,integer,uuid),public.admin_audit_recent(),public.admin_action(text,jsonb) from public,anon,authenticated;
grant execute on function public.app_active(),public.admin_accounts(text,integer),public.admin_snapshot(uuid,date),public.admin_activities(uuid,integer,uuid),public.admin_audit_recent(),public.admin_action(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;

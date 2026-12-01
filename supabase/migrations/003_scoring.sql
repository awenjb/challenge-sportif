-- 003: optional advanced scoring settings; apply after 002, once.
begin;
alter table public.rules add column second_rate_limit numeric,
 add column final_rate numeric not null default 0,
 add column weekly_points_cap numeric,
 add column rounding text not null default 'none',
 add constraint rules_second_limit check(second_rate_limit is null or (full_rate_limit is not null and second_rate_limit>full_rate_limit and second_rate_limit<'Infinity'::numeric)),
 add constraint rules_final_rate check(final_rate between 0 and 1),
 add constraint rules_points_cap check(weekly_points_cap is null or (weekly_points_cap>=0 and weekly_points_cap<'Infinity'::numeric)),
 add constraint rules_rounding check(rounding in ('none','floor','nearest'));
create function public.compute_rule_points(q numeric,u numeric,l numeric,x numeric,l2 numeric,x2 numeric,cap numeric,round_mode text) returns numeric language sql immutable set search_path='' as $$
 with base as (
 select (least(q,coalesce(l,q))+
 greatest(least(q,coalesce(l2,q))-coalesce(l,q),0)*x+
 case when l2 is null then 0 else greatest(q-l2,0)*x2 end)/u as pts
 ),rounded as (
 select case round_mode when 'floor' then floor(pts) when 'nearest' then round(pts) else pts end as pts from base
 )
 select least(pts,coalesce(cap,pts)) from rounded
$$;
create or replace function public.score_members(p_challenge uuid,p_week date) returns table(user_id uuid,team_id uuid,points numeric,weekly_points numeric)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q from public.activities a where a.challenge_id=p_challenge group by 1,2,3
 ),scores as (
 select q.user_id,q.wk,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts from quantities q join public.rules r on r.id=q.rule_id
 )
 select m.user_id,m.team_id,coalesce(sum(s.pts),0),coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
$$;
create or replace function public.admin_action(p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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

revoke execute on function public.compute_rule_points(numeric,numeric,numeric,numeric,numeric,numeric,numeric,text) from public,anon,authenticated;
notify pgrst,'reload schema';
commit;

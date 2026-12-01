-- 009: participant profiles and configurable weekly group bonus.
begin;
alter table public.challenges add column group_bonus_points numeric not null default 0 check(group_bonus_points between 0 and 1000), add column group_bonus_min_members integer not null default 3 check(group_bonus_min_members between 1 and 50);
alter table public.challenges alter column group_bonus_points set default 10;
alter table public.activities add column group_member_ids uuid[] not null default '{}'::uuid[];
-- Validate declarations at write time, retaining historical valid claims after transfers.
create function public.validate_group_activity() returns trigger language plpgsql security definer set search_path='' as $$
declare min_members integer;bonus numeric;team uuid;n integer;
begin
 if tg_op='UPDATE' then
  if new.group_member_ids=old.group_member_ids and new.user_id=old.user_id and new.challenge_id=old.challenge_id then return new;end if;
 end if;
 if cardinality(new.group_member_ids)=0 then return new;end if;
 select c.group_bonus_points,c.group_bonus_min_members,m.team_id into bonus,min_members,team from public.challenges c join public.memberships m on m.challenge_id=c.id where c.id=new.challenge_id and m.user_id=new.user_id;
 if bonus is null or bonus<=0 or team is null or cardinality(new.group_member_ids)<min_members or cardinality(new.group_member_ids)>50 or new.user_id=any(new.group_member_ids) then raise exception 'Activité de groupe : sélection invalide';end if;
 select count(*) into n from public.memberships m join public.profiles p on p.id=m.user_id where m.challenge_id=new.challenge_id and m.team_id=team and not p.suspended and m.user_id=any(new.group_member_ids);
 if n<>cardinality(new.group_member_ids) then raise exception 'Sélectionne uniquement des coéquipiers actifs distincts';end if;
 return new;
end$$;
create trigger validate_group_activity before insert or update on public.activities for each row execute function public.validate_group_activity();
create function public.group_bonus_days(p_challenge uuid) returns table(user_id uuid,activity_date date,points numeric) language sql stable security definer set search_path='' as $$
 select a.user_id,min(a.activity_date),c.group_bonus_points
 from public.activities a join public.challenges c on c.id=a.challenge_id
 where a.challenge_id=p_challenge and c.group_bonus_points>0 and cardinality(a.group_member_ids)>=c.group_bonus_min_members
 group by a.user_id,date_trunc('week',a.activity_date::timestamp),c.group_bonus_points
$$;
create function public.admin_set_group_bonus(p_challenge uuid,p_points numeric,p_min_members integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_points is null or p_min_members is null then raise exception 'Paramètres manquants';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for update;
 if not found then raise exception 'Édition clôturée ou introuvable';end if;
 if exists(select 1 from public.activities where challenge_id=p_challenge and cardinality(group_member_ids)>0) then raise exception 'Bonus verrouillé : des activités de groupe existent déjà';end if;
 update public.challenges set group_bonus_points=p_points,group_bonus_min_members=p_min_members where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_group_bonus',p_challenge::text,jsonb_build_object('points',p_points,'min_members',p_min_members));
end$$;
-- Profiles: self or current teammates only, no email, no other participants' identities in group claims.
create function public.participant_profile(p_challenge uuid,p_user uuid,p_week date,p_offset integer default 0) returns jsonb language sql stable security definer set search_path='' as $$
 with allowed as (
 select target.user_id,p.display_name,t.name team_name
 from public.memberships viewer join public.memberships target on target.challenge_id=viewer.challenge_id join public.challenges c on c.id=viewer.challenge_id join public.profiles p on p.id=target.user_id left join public.teams t on t.id=target.team_id
 where viewer.user_id=auth.uid() and viewer.challenge_id=p_challenge and target.user_id=p_user and public.app_active() and (c.status<>'draft' or public.is_admin())
 and (target.user_id=viewer.user_id or (viewer.team_id is not null and target.team_id=viewer.team_id))
 ), rows as (
 select a.id,a.activity_date,r.label,r.unit,a.quantity,cardinality(a.group_member_ids)>0 as is_group
 from public.activities a join public.rules r on r.id=a.rule_id join allowed x on x.user_id=a.user_id
 where a.challenge_id=p_challenge order by a.activity_date desc,a.id limit 50 offset greatest(coalesce(p_offset,0),0)
 )
 select jsonb_build_object('id',x.user_id,'name',x.display_name,'team',x.team_name,'points',s.points,'weekly_points',s.weekly_points,
 'total',(select count(*) from public.activities a where a.challenge_id=p_challenge and a.user_id=x.user_id),
 'rows',(select coalesce(jsonb_agg(to_jsonb(r) order by r.activity_date desc,r.id),'[]'::jsonb) from rows r))
 from allowed x join public.score_members(p_challenge,p_week) s on s.user_id=x.user_id
$$;
create or replace function public.score_members(p_challenge uuid,p_week date) returns table(user_id uuid,team_id uuid,points numeric,weekly_points numeric)
language sql stable security definer set search_path='' as $$
 with quantities as (
 select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q from public.activities a where a.challenge_id=p_challenge group by 1,2,3
 ),scores as (
 select q.user_id,q.wk,public.compute_rule_points(q.q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts from quantities q join public.rules r on r.id=q.rule_id
 union all select b.user_id,date_trunc('week',b.activity_date::timestamp)::date,b.points from public.group_bonus_days(p_challenge) b
 )
 select m.user_id,m.team_id,coalesce(sum(s.pts),0),coalesce(sum(s.pts) filter(where s.wk=date_trunc('week',p_week::timestamp)::date),0) from public.memberships m left join scores s on s.user_id=m.user_id where m.challenge_id=p_challenge group by m.user_id,m.team_id
$$;
create or replace function public.my_team_timeline(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.starts_on,least(c.ends_on,(now() at time zone 'America/Toronto')::date) as last_day
  from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select m.user_id,p.display_name from public.memberships m join own o on o.team_id=m.team_id join public.profiles p on p.id=m.user_id
  where m.challenge_id=p_challenge
 ), daily as (
  select a.user_id,a.rule_id,a.activity_date,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) q
  from public.activities a join members m on m.user_id=a.user_id cross join own o
  where a.challenge_id=p_challenge and a.activity_date between o.starts_on and o.last_day group by 1,2,3,4
 ), running as (
  select d.*,sum(q) over(partition by user_id,rule_id,wk order by activity_date rows unbounded preceding) cumulative_q from daily d
 ), scores as (
  select q.user_id,q.rule_id,q.wk,q.activity_date,public.compute_rule_points(q.cumulative_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) pts
  from running q join public.rules r on r.id=q.rule_id
 ), increments as (
  select user_id,activity_date,pts-lag(pts,1,0::numeric) over(partition by user_id,rule_id,wk order by activity_date) delta from scores
 ), daily_delta as (
  select user_id,activity_date,sum(delta) delta from (select * from increments union all select b.user_id,b.activity_date,b.points from public.group_bonus_days(p_challenge) b join members m on m.user_id=b.user_id cross join own o where b.activity_date between o.starts_on and o.last_day) d group by 1,2
 ), totals as (
  select user_id,activity_date,sum(delta) over(partition by user_id order by activity_date rows unbounded preceding) points from daily_delta
 )
 select jsonb_build_object('team_id',o.team_id,'starts_on',o.starts_on,'ends_on',o.last_day,
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',(select coalesce(jsonb_agg(jsonb_build_object('date',t.activity_date,'points',t.points) order by t.activity_date),'[]'::jsonb) from totals t where t.user_id=m.user_id)) order by m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
$$;
create or replace function public.my_team_details(p_challenge uuid,p_week date) returns jsonb language sql stable security definer set search_path='' as $$
 with own as (
  select m.team_id,c.team_scoring,c.max_team_size from public.memberships m join public.challenges c on c.id=m.challenge_id
  where m.user_id=auth.uid() and m.challenge_id=p_challenge and m.team_id is not null and public.app_active()
   and (c.status<>'draft' or public.is_admin())
 ), members as (
  select s.user_id,p.display_name,s.points,s.weekly_points
  from public.score_members(p_challenge,p_week) s join own o on o.team_id=s.team_id join public.profiles p on p.id=s.user_id
 ), quantities as (
  select a.user_id,a.rule_id,sum(a.quantity) quantity
  from public.activities a join members m on m.user_id=a.user_id
  where a.challenge_id=p_challenge and date_trunc('week',a.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date
  group by a.user_id,a.rule_id
 ), breakdown as (
  select q.user_id,q.rule_id,r.label,r.unit,q.quantity,public.compute_rule_points(q.quantity,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding) points
  from quantities q join public.rules r on r.id=q.rule_id
 )
 select jsonb_build_object('team_id',o.team_id,'mode',o.team_scoring,'max_team_size',o.max_team_size,
 'points',coalesce((select case when o.team_scoring='average' then avg(m.points) else sum(m.points) end from members m),0),
 'weekly_points',coalesce((select case when o.team_scoring='average' then avg(m.weekly_points) else sum(m.weekly_points) end from members m),0),
 'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'weekly_points',m.weekly_points,'group_bonus',coalesce((select sum(b.points) from public.group_bonus_days(p_challenge) b where b.user_id=m.user_id and date_trunc('week',b.activity_date::timestamp)::date=date_trunc('week',p_week::timestamp)::date),0),'activities',(select coalesce(jsonb_agg(jsonb_build_object('rule_id',b.rule_id,'label',b.label,'unit',b.unit,'quantity',b.quantity,'points',b.points) order by b.points desc,b.label),'[]'::jsonb) from breakdown b where b.user_id=m.user_id)) order by m.weekly_points desc,m.display_name,m.user_id),'[]'::jsonb) from members m))
 from own o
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
    update public.challenges set name=nm,description=coalesce(p_data->>'description',c.description),starts_on=(p_data->>'starts_on')::date,ends_on=(p_data->>'ends_on')::date,max_team_size=(p_data->>'max_team_size')::integer,team_scoring=p_data->>'team_scoring' where id=cid;
   else
    update public.challenges set name=nm,description=coalesce(p_data->>'description',c.description) where id=cid;
   end if;
  when 'duplicate' then
   insert into public.challenges(name,starts_on,ends_on,max_team_size,team_scoring,description,group_bonus_points,group_bonus_min_members) values(trim(p_data->>'name'),(p_data->>'starts_on')::date,(p_data->>'ends_on')::date,c.max_team_size,c.team_scoring,coalesce(p_data->>'description',c.description),c.group_bonus_points,c.group_bonus_min_members) returning id into new_id;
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
revoke execute on function public.validate_group_activity(),public.group_bonus_days(uuid),public.admin_set_group_bonus(uuid,numeric,integer),public.participant_profile(uuid,uuid,date,integer) from public,anon,authenticated;
grant execute on function public.admin_set_group_bonus(uuid,numeric,integer),public.participant_profile(uuid,uuid,date,integer) to authenticated;
notify pgrst,'reload schema';
commit;

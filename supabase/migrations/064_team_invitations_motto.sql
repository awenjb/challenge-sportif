-- 064: team mottos and explicit, authenticated invitations. Existing teams keep an empty motto.
begin;
alter table public.teams add column if not exists motto text not null default '';
alter table public.teams drop constraint if exists teams_motto_check;
alter table public.teams add constraint teams_motto_check check(length(motto)<=120);
create or replace function public.my_edition_context(p_challenge uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('member',jsonb_build_object('team_id',m.team_id,'display_name',coalesce(m.display_name,p.display_name)),
 'team',case when t.id is null then null else jsonb_build_object('id',t.id,'name',t.name,'emblem',t.emblem,'motto',t.motto,'invite_code',t.invite_code,'members',(select count(*) from public.memberships m2 where m2.team_id=t.id)) end)
 from public.memberships m join public.challenges c on c.id=m.challenge_id join public.profiles p on p.id=m.user_id
 left join public.teams t on t.id=m.team_id and t.challenge_id=m.challenge_id
 where m.challenge_id=p_challenge and m.user_id=auth.uid() and public.app_active() and (c.status<>'draft' or public.can_manage_event(c.id))
$$;
create or replace function public.team_profile(p_challenge uuid,p_team uuid,p_week date)
returns jsonb language sql stable security definer set search_path='' set jit=off as $$
  with own as materialized (
    select t.id team_id,t.name,t.emblem,t.motto,c.team_scoring,c.max_team_size,c.starts_on,c.ends_on
    from public.teams t join public.challenges c on c.id=t.challenge_id
    where t.id=p_team and t.challenge_id=p_challenge and public.app_active()
      and (c.status<>'draft' or public.is_admin())
      and (public.is_admin() or exists(select 1 from public.memberships v where v.challenge_id=p_challenge and v.user_id=auth.uid()))
  ), roster as materialized (
    select m.user_id,coalesce(m.display_name,p.display_name) display_name from own o join public.memberships m on m.team_id=o.team_id and m.challenge_id=p_challenge
    join public.profiles p on p.id=m.user_id
  ), activity_rows as materialized (
    select a.user_id,a.rule_id,a.activity_date,a.quantity from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from activity_rows a group by 1,2,3
  ), all_breakdown as materialized (
    select q.user_id, q.rule_id, q.wk, r.label, r.unit, q.quantity,
      public.compute_rule_points(
        q.quantity, r.units_per_point, r.full_rate_limit, r.excess_rate,
        r.second_rate_limit, r.final_rate, r.weekly_points_cap, r.rounding
      ) points
    from quantities q
    join public.rules r on r.id = q.rule_id
  ), bonus_rows as materialized (
    select b.user_id, b.id::text id, b.activity_date,
      e.title label, b.points, 'qr'::text kind
    from public.bonus_claims b
    join public.bonus_events e on e.id = b.event_id
    join roster m on m.user_id = b.user_id
    where b.challenge_id = p_challenge

    union all

    select b.user_id, 'group-' || b.activity_date::text, b.activity_date,
      'Bonus de groupe', b.points, 'group'
    from own o cross join lateral public.scoped_group_bonus_days(p_challenge,null,o.team_id) b

    union all

    select b.user_id, b.bonus_id::text || '-' || b.activity_date::text,
      b.activity_date, b.title, b.points, 'automatic'
    from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,o.team_id) b
  ), totals as (
    select d.user_id,sum(d.points) points,sum(d.points) filter(where d.wk=date_trunc('week',p_week::timestamp)::date) weekly_points
    from (select user_id,wk,points from all_breakdown union all select user_id,date_trunc('week',activity_date::timestamp)::date,points from bonus_rows) d group by d.user_id
  ), members as materialized (
    select r.user_id,r.display_name,coalesce(t.points,0) points,coalesce(t.weekly_points,0) weekly_points from roster r left join totals t on t.user_id=r.user_id

  )
  , collective_awards as materialized (select a.* from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a), week_totals as (
    select x.wk,sum(x.sport)/d.n sport_points,sum(x.bonus)/d.n+sum(x.collective) bonus_points
    from (
      select wk,points sport,0::numeric bonus,0::numeric collective from all_breakdown
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points,0::numeric from bonus_rows
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,0::numeric,points from collective_awards
    ) x cross join (select case when o.team_scoring='average' then greatest(1,(select count(*) from roster)) else 1 end::numeric n from own o) d
    group by x.wk,d.n
  ), team_honors as materialized (
    select h.* from own o cross join lateral public.success_awards_from_bonuses(p_challenge,(select r.user_id from roster r order by r.user_id limit 1),true,
      (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b)) h
    where h.scope='team'
  )

  select jsonb_build_object(
    'team_id', o.team_id,'name',o.name,'emblem',o.emblem,'motto',o.motto,
    'collective_bonus_points',(select coalesce(sum(a.points),0) from collective_awards a),
    'collective_weekly_points',(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'visible_collective_awards',(select coalesce(jsonb_agg(jsonb_build_object('id',a.bonus_id::text||':'||a.bucket::text,'title',b.title,'points',a.points,'activity_date',a.activity_date) order by a.activity_date desc,b.title,a.bonus_id),'[]'::jsonb) from collective_awards a join public.collective_bonuses b on b.id=a.bonus_id where b.visible),
    'activity_count',(select count(*) from activity_rows),
    'active_days',(select count(distinct activity_date) from activity_rows),
    'sports_count',(select count(distinct rule_id) from activity_rows),
    'weekly_totals',(select coalesce(jsonb_agg(jsonb_build_object('week',w.wk,'sport_points',coalesce(t.sport_points,0),'bonus_points',coalesce(t.bonus_points,0)) order by w.wk),'[]'::jsonb)
       from (select generate_series(date_trunc('week',o.starts_on::timestamp),date_trunc('week',o.ends_on::timestamp),interval '7 days')::date wk) w
       left join week_totals t on t.wk=w.wk),
    'honors',(select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.id),'[]'::jsonb) from team_honors h),
    'success_catalog',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled and s.scope='team'),
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),

    'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'weekly_points',m.weekly_points) order by m.points desc,m.display_name,m.user_id),'[]'::jsonb) from members m)
  )
  from own o
$$;
create or replace function public.set_my_team_motto(p_challenge uuid,p_motto text) returns text
language plpgsql security definer set search_path='' as $$
declare tid uuid; val text:=btrim(p_motto);
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 if val is null or length(val)>120 or val ~ '[[:cntrl:]]' then raise exception 'Devise invalide (120 caractères maximum)';end if;
 perform 1 from public.challenges where id=p_challenge and status='published' and not archived and ends_on>=(now() at time zone 'America/Toronto')::date for share;
 if not found then raise exception 'Cet événement n’est plus modifiable';end if;
 select team_id into tid from public.memberships where challenge_id=p_challenge and user_id=auth.uid() for share;
 if tid is null then raise exception 'Tu ne fais pas partie d’une équipe';end if;
 update public.teams set motto=val where id=tid and challenge_id=p_challenge;
 if not found then raise exception 'Équipe introuvable';end if;
 return val;
end$$;
create or replace function public.team_invitation_preview(p_challenge uuid,p_code text) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object('challenge_id',c.id,'challenge_name',c.name,'team_id',t.id,'team_name',t.name,'motto',t.motto,
 'members',(select count(*) from public.memberships m where m.team_id=t.id and m.challenge_id=c.id),'max_team_size',c.max_team_size,
 'already_member',coalesce((select m.team_id=t.id from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()),false),
 'other_team',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid() and m.team_id is not null and m.team_id<>t.id),
 'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()))
 from public.teams t join public.challenges c on c.id=t.challenge_id
 where public.app_active() and t.challenge_id=p_challenge and t.invite_code=lower(btrim(p_code))
 and c.status='published' and not c.archived and c.ends_on>=(now() at time zone 'America/Toronto')::date
$$;
create or replace function public.accept_team_invitation(p_challenge uuid,p_code text) returns uuid
language plpgsql security definer set search_path='' as $$
declare tid uuid; existing uuid; lim integer;
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 select c.max_team_size into lim from public.challenges c where c.id=p_challenge and c.status='published' and not c.archived and c.ends_on>=(now() at time zone 'America/Toronto')::date for share;
 if not found then raise exception 'Cette invitation n’est plus valide';end if;
 select t.id into tid from public.teams t where t.challenge_id=p_challenge and t.invite_code=lower(btrim(p_code));
 if tid is null then raise exception 'Invitation invalide';end if;
 perform public.enroll(p_challenge);
 select m.team_id into existing from public.memberships m where m.challenge_id=p_challenge and m.user_id=auth.uid() for update;
 if existing=tid then return tid;end if;
 if existing is not null then raise exception 'Tu fais déjà partie d’une autre équipe';end if;
 -- Match the existing membership -> team lock order to avoid deadlocks with manual joins.
 perform 1 from public.teams t where t.id=tid and t.challenge_id=p_challenge and t.invite_code=lower(btrim(p_code)) for update;
 if not found then raise exception 'Invitation invalide';end if;
 if lim is not null and (select count(*) from public.memberships m where m.challenge_id=p_challenge and m.team_id=tid)>=lim then raise exception 'Cette équipe est complète';end if;
 perform public.join_team(p_challenge,p_code);
 return tid;
end$$;
revoke execute on function public.set_my_team_motto(uuid,text),public.team_invitation_preview(uuid,text),public.accept_team_invitation(uuid,text) from public,anon,authenticated;
grant execute on function public.set_my_team_motto(uuid,text),public.team_invitation_preview(uuid,text),public.accept_team_invitation(uuid,text) to authenticated;
create or replace function public.my_team_details(
  p_challenge uuid,
  p_week date
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  -- Resolve the authenticated member's team and its scoring mode.
  with own as (
    select m.team_id, c.team_scoring, c.max_team_size,c.starts_on,c.ends_on
    from public.memberships m
    join public.challenges c on c.id = m.challenge_id
    where m.user_id = auth.uid()
      and m.challenge_id = p_challenge
      and m.team_id is not null
      and public.app_active()
      and (c.status <> 'draft' or public.is_admin())
  ), roster as materialized (
    select m.user_id,coalesce(m.display_name,p.display_name) display_name from own o join public.memberships m on m.team_id=o.team_id and m.challenge_id=p_challenge
    join public.profiles p on p.id=m.user_id
  ), activity_rows as materialized (
    select a.user_id,a.rule_id,a.activity_date,a.quantity from roster m join public.activities a on a.user_id=m.user_id and a.challenge_id=p_challenge
  ), quantities as (
    select a.user_id,a.rule_id,date_trunc('week',a.activity_date::timestamp)::date wk,sum(a.quantity) quantity
    from activity_rows a group by 1,2,3
  ), all_breakdown as materialized (
    select q.user_id, q.rule_id, q.wk, r.label, r.unit, q.quantity,
      public.compute_rule_points(
        q.quantity, r.units_per_point, r.full_rate_limit, r.excess_rate,
        r.second_rate_limit, r.final_rate, r.weekly_points_cap, r.rounding
      ) points
    from quantities q
    join public.rules r on r.id = q.rule_id
  ), breakdown as (
    select * from all_breakdown where wk=date_trunc('week',p_week::timestamp)::date
  -- Keep only genuinely earned bonuses, with the same sources as scoring.
  ), bonus_rows as materialized (
    select b.user_id, b.id::text id, b.activity_date,
      e.title label, b.points, 'qr'::text kind
    from public.bonus_claims b
    join public.bonus_events e on e.id = b.event_id
    join roster m on m.user_id = b.user_id
    where b.challenge_id = p_challenge

    union all

    select b.user_id, 'group-' || b.activity_date::text, b.activity_date,
      'Bonus de groupe', b.points, 'group'
    from own o cross join lateral public.scoped_group_bonus_days(p_challenge,null,o.team_id) b

    union all

    select b.user_id, b.bonus_id::text || '-' || b.activity_date::text,
      b.activity_date, b.title, b.points, 'automatic'
    from own o cross join lateral public.scoped_automatic_bonus_days(p_challenge,null,o.team_id) b
  ), totals as (
    select d.user_id,sum(d.points) points,sum(d.points) filter(where d.wk=date_trunc('week',p_week::timestamp)::date) weekly_points
    from (select user_id,wk,points from all_breakdown union all select user_id,date_trunc('week',activity_date::timestamp)::date,points from bonus_rows) d group by d.user_id
  ), members as materialized (
    select r.user_id,r.display_name,coalesce(t.points,0) points,coalesce(t.weekly_points,0) weekly_points from roster r left join totals t on t.user_id=r.user_id
  ), weekly_bonuses as (
    select *
    from bonus_rows
    where date_trunc('week', activity_date::timestamp)::date
      = date_trunc('week', p_week::timestamp)::date
  ), shown as materialized (
    select b.id,b.title,b.threshold,b.points,b.frequency,b.starts_on,b.ends_on,
      date_trunc('week',p_week::timestamp)::date wk
    from public.automatic_bonuses b cross join own o
    where b.challenge_id=p_challenge and b.criterion='team_points' and b.enabled and b.show_team_progress
      and b.starts_on<=date_trunc('week',p_week::timestamp)::date+6
      and b.ends_on>=date_trunc('week',p_week::timestamp)::date
  ), progress_quantities as (
    -- For partial weeks use the difference in capped weekly sports scores.
    select b.id,a.user_id,a.rule_id,
      coalesce(sum(a.quantity) filter(where a.activity_date<b.starts_on),0) before_q,
      sum(a.quantity) through_q
    from shown b join public.activities a on a.challenge_id=p_challenge
      and a.activity_date>=b.wk and a.activity_date<=least(b.wk+6,b.ends_on)
    join members m on m.user_id=a.user_id
    group by b.id,a.user_id,a.rule_id
  ), progress_scores as (
    select q.id,q.user_id,sum(
      public.compute_rule_points(q.through_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
      - public.compute_rule_points(q.before_q,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)
    ) points from progress_quantities q join public.rules r on r.id=q.rule_id group by q.id,q.user_id
  ), progress_members as (
    select b.id,m.user_id,m.display_name,coalesce(s.points,0) points,
      exists(select 1 from bonus_rows a where a.user_id=m.user_id and a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text and a.activity_date between b.wk and b.wk+6) earned,
      (b.frequency='once' and exists(select 1 from bonus_rows a where a.user_id=m.user_id and a.kind='automatic' and a.id=b.id::text||'-'||a.activity_date::text and a.activity_date<b.wk)) earned_before
    from shown b cross join members m left join progress_scores s on s.id=b.id and s.user_id=m.user_id
  )
  , collective_awards as materialized (select a.* from own o cross join lateral public.collective_bonus_awards(p_challenge,o.team_id) a), week_totals as (
    select x.wk,sum(x.sport)/d.n sport_points,sum(x.bonus)/d.n+sum(x.collective) bonus_points
    from (
      select wk,points sport,0::numeric bonus,0::numeric collective from all_breakdown
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,points,0::numeric from bonus_rows
      union all select date_trunc('week',activity_date::timestamp)::date,0::numeric,0::numeric,points from collective_awards
    ) x cross join (select case when o.team_scoring='average' then greatest(1,(select count(*) from roster)) else 1 end::numeric n from own o) d
    group by x.wk,d.n
  ), team_honors as materialized (
    select h.* from own o cross join lateral public.success_awards_from_bonuses(p_challenge,auth.uid(),true,
      (select coalesce(jsonb_agg(jsonb_build_object('user_id',b.user_id,'activity_date',b.activity_date)),'[]'::jsonb) from bonus_rows b)) h
    where h.scope='team'
  )
  select jsonb_build_object(
    'team_id', o.team_id,
    'emblem',(select t.emblem from public.teams t where t.id=o.team_id),
    'motto',(select t.motto from public.teams t where t.id=o.team_id),
    'collective_bonus_points',(select coalesce(sum(a.points),0) from collective_awards a),
    'collective_weekly_points',(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'collective_bonuses',public.collective_bonus_cards(p_challenge,o.team_id,p_week),
    'activity_count',(select count(*) from activity_rows),
    'active_days',(select count(distinct activity_date) from activity_rows),
    'sports_count',(select count(distinct rule_id) from activity_rows),
    'weekly_totals',(select coalesce(jsonb_agg(jsonb_build_object('week',w.wk,'sport_points',coalesce(t.sport_points,0),'bonus_points',coalesce(t.bonus_points,0)) order by w.wk),'[]'::jsonb)
       from (select generate_series(date_trunc('week',o.starts_on::timestamp),date_trunc('week',o.ends_on::timestamp),interval '7 days')::date wk) w
       left join week_totals t on t.wk=w.wk),
    'honors',(select coalesce(jsonb_agg(to_jsonb(h)-'user_id' order by h.activity_date desc,h.id),'[]'::jsonb) from team_honors h),
    'success_catalog',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'label',s.title,'description',s.description,'scope',s.scope,'icon',s.icon,'frequency',s.frequency,'starts_on',s.starts_on,'ends_on',s.ends_on) order by s.sort_order,s.id),'[]'::jsonb) from public.event_successes s where s.challenge_id=p_challenge and s.enabled and s.scope='team'),
    'mode', o.team_scoring,
    'max_team_size', o.max_team_size,
    'points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.points) else sum(m.points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a),
    'weekly_points', coalesce((
      select case when o.team_scoring = 'average'
        then avg(m.weekly_points) else sum(m.weekly_points) end
      from members m
    ), 0)+(select coalesce(sum(a.points),0) from collective_awards a where a.activity_date between date_trunc('week',p_week::timestamp)::date and date_trunc('week',p_week::timestamp)::date+6),
    'bonus_progress', (select coalesce(jsonb_agg(jsonb_build_object(
      'id',b.id,'title',b.title,'threshold',b.threshold,'points',b.points,
      'frequency',b.frequency,'starts_on',b.starts_on,'ends_on',b.ends_on,
      'members',(select coalesce(jsonb_agg(jsonb_build_object('id',m.user_id,'name',m.display_name,'points',m.points,'earned',m.earned,'earned_before',m.earned_before) order by m.display_name,m.user_id),'[]'::jsonb) from progress_members m where m.id=b.id)
    ) order by b.title,b.id),'[]'::jsonb) from shown b),
    'members', (
      select coalesce(jsonb_agg(
        jsonb_build_object(
          'id', m.user_id,
          'name', m.display_name,
          'points', m.points,
          'weekly_points', m.weekly_points,
          -- Retain the existing totals for older clients.
          'group_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'group'
          ), 0),
          'qr_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'qr'
          ), 0),
          'automatic_bonus', coalesce((
            select sum(b.points) from weekly_bonuses b
            where b.user_id = m.user_id and b.kind = 'automatic'
          ), 0),
          'bonus_rows', (
            select coalesce(jsonb_agg(
              jsonb_build_object(
                'id', b.id,
                'label', b.label,
                'activity_date', b.activity_date,
                'points', b.points,
                'kind', b.kind
              ) order by b.activity_date desc, b.kind, b.id
            ), '[]'::jsonb)
            from weekly_bonuses b
            where b.user_id = m.user_id
          ),
          'activities', (
            select coalesce(jsonb_agg(
              jsonb_build_object(
                'rule_id', b.rule_id,
                'label', b.label,
                'unit', b.unit,
                'quantity', b.quantity,
                'points', b.points
              ) order by b.points desc, b.label
            ), '[]'::jsonb)
            from breakdown b
            where b.user_id = m.user_id
          )
        ) order by m.weekly_points desc, m.display_name, m.user_id
      ), '[]'::jsonb)
      from members m
    )
  )
  from own o
$$;
-- Save both identity fields in one transaction; legacy RPCs remain compatible.
create or replace function public.set_my_team_identity(p_challenge uuid,p_emblem text,p_motto text) returns void
language plpgsql security definer set search_path='' as $$
declare tid uuid; val text:=btrim(p_motto);
begin
 if not public.app_active() then raise exception 'Accès refusé';end if;
 if val is null or length(val)>120 or val ~ '[[:cntrl:]]' then raise exception 'Devise invalide (120 caractères maximum)';end if;
 perform 1 from public.challenges where id=p_challenge and status='published' and not archived and ends_on>=(now() at time zone 'America/Toronto')::date for share;
 if not found then raise exception 'Cet événement n’est plus modifiable';end if;
 select team_id into tid from public.memberships where challenge_id=p_challenge and user_id=auth.uid() for share;
 if tid is null then raise exception 'Tu ne fais pas partie d’une équipe';end if;
 update public.teams set emblem=p_emblem,motto=val where id=tid and challenge_id=p_challenge and (emblem is distinct from p_emblem or motto is distinct from val);
end$$;
revoke execute on function public.set_my_team_identity(uuid,text,text) from public,anon,authenticated;
grant execute on function public.set_my_team_identity(uuid,text,text) to authenticated;
notify pgrst,'reload schema';
commit;

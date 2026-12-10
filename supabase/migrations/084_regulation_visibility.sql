-- 084: disclose only the existence of regulations that the caller may read.
-- Reuse the existing catalogue/context/invitation responses: no extra request
-- for empty cards and the regulation body still loads on demand.
begin;
create or replace function public.event_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'has_regulation',(c.access_mode='public' and c.outsider_preview and exists(select 1 from public.event_regulations r where r.challenge_id=c.id)),'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'status',c.status,'participant_count',(select count(*) from public.memberships m where m.challenge_id=c.id)) order by c.starts_on,c.id),'[]'::jsonb)
 from public.challenges c where c.listed and not c.archived and c.status in ('published','closed')
$$;
create or replace function public.my_app_context() returns jsonb language sql stable security definer set search_path='' as $$
 with me as (select p.id,p.display_name,p.suspended,public.is_admin() is_admin from public.profiles p where p.id=auth.uid()),
 access as materialized (select m.challenge_id from public.event_moderators m join me p on p.id=m.user_id where not p.suspended)
 select jsonb_build_object('profile',jsonb_build_object('display_name',p.display_name,'suspended',p.suspended),'is_admin',p.is_admin,
 'event_ids',coalesce((select jsonb_agg(a.challenge_id order by a.challenge_id) from access a),'[]'::jsonb),
 'challenges',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('enrolled',m.user_id is not null,'has_regulation',((p.is_admin or exists(select 1 from access a where a.challenge_id=c.id) or (c.status<>'draft' and (m.user_id is not null or (c.access_mode='public' and c.listed and c.outsider_preview)))) and exists(select 1 from public.event_regulations r where r.challenge_id=c.id)),'participant_count',(select count(*) from public.memberships n where n.challenge_id=c.id)) order by c.starts_on desc,c.id)
 from public.challenges c left join public.memberships m on m.challenge_id=c.id and m.user_id=p.id
 where not p.suspended and (p.is_admin or exists(select 1 from access a where a.challenge_id=c.id)
 or (c.status<>'draft' and (m.user_id is not null or (c.access_mode='public' and c.listed and not c.archived))))),'[]'::jsonb))
 from me p
$$;
create or replace function public.event_invitation_preview(p_event uuid,p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'visual_theme',c.visual_theme,'visual_style',c.visual_style,'motto',c.motto,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'has_regulation',((c.access_mode='private' or public.event_can_read(c.id)) and exists(select 1 from public.event_regulations r where r.challenge_id=c.id)),'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()),'max_team_size',c.max_team_size,'team_scoring',c.team_scoring,
 'preview_rules',case when c.access_mode='public' and c.outsider_preview and public.event_can_read(c.id) then coalesce((select jsonb_agg(jsonb_build_object('label',r.label,'unit',r.unit,'units_per_point',r.units_per_point,'full_rate_limit',r.full_rate_limit,'excess_rate',r.excess_rate) order by r.sort_order,r.id) from public.rules r where r.challenge_id=c.id),'[]'::jsonb) else '[]'::jsonb end)
 from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where public.app_active() and c.status='published' and not c.archived and
 (exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) or (c.registration_open and c.ends_on>=(now() at time zone 'America/Toronto')::date))
 and ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
$$;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 84 $$;
notify pgrst,'reload schema';
commit;

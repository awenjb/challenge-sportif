-- 069: include participant counts in the existing authorized edition context.
begin;
create or replace function public.my_app_context() returns jsonb language sql stable security definer set search_path='' as $$
 with me as (select p.id,p.display_name,p.suspended,public.is_admin() is_admin from public.profiles p where p.id=auth.uid()),
 access as materialized (select m.challenge_id from public.event_moderators m join me p on p.id=m.user_id where not p.suspended)
 select jsonb_build_object('profile',jsonb_build_object('display_name',p.display_name,'suspended',p.suspended),'is_admin',p.is_admin,
 'event_ids',coalesce((select jsonb_agg(a.challenge_id order by a.challenge_id) from access a),'[]'::jsonb),
 'challenges',coalesce((select jsonb_agg(to_jsonb(c)||jsonb_build_object('enrolled',m.user_id is not null,'participant_count',(select count(*) from public.memberships n where n.challenge_id=c.id)) order by c.starts_on desc,c.id)
 from public.challenges c left join public.memberships m on m.challenge_id=c.id and m.user_id=p.id
 where not p.suspended and (p.is_admin or exists(select 1 from access a where a.challenge_id=c.id)
 or (c.status<>'draft' and (m.user_id is not null or (c.access_mode='public' and c.listed and not c.archived))))),'[]'::jsonb))
 from me p
$$;
notify pgrst,'reload schema';
commit;

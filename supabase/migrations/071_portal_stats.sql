begin;
create or replace function public.my_portal_stats(p_event_ids uuid[]) returns jsonb
language plpgsql volatile security definer set search_path='' set jit=off as $$
declare e record; bundle jsonb; individual jsonb; own_team jsonb; result jsonb:='{}'::jsonb;
 wk date:=date_trunc('week',(now() at time zone 'America/Toronto')::date::timestamp)::date;
begin
 if not public.app_active() then return result;end if;
 for e in select m.challenge_id,m.team_id from public.memberships m join public.challenges c on c.id=m.challenge_id
 where m.user_id=auth.uid() and m.challenge_id=any(coalesce(p_event_ids,'{}'::uuid[])) and c.status<>'draft'
 order by m.challenge_id loop
  bundle:=public.ranking_bundle(e.challenge_id,wk);
  select x into individual from jsonb_array_elements(coalesce(bundle->'individual','[]'::jsonb)) x where x->>'id'=auth.uid()::text;
  select x into own_team from jsonb_array_elements(coalesce(bundle->'teams','[]'::jsonb)) x where x->>'id'=e.team_id::text;
  result:=result||jsonb_build_object(e.challenge_id::text,jsonb_build_object('points',individual->'points','rank',individual->'total_rank','team_rank',own_team->'total_rank','team_name',own_team->'name'));
 end loop;
 return result;
end$$;
revoke all on function public.my_portal_stats(uuid[]) from public,anon,authenticated;
grant execute on function public.my_portal_stats(uuid[]) to authenticated;
notify pgrst,'reload schema';
commit;

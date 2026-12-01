begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.rename_my_profile('  Nouveau   nom  ');
do $$begin
 if (select display_name from public.profiles where id=auth.uid()) is distinct from 'Nouveau nom' then raise exception 'Rename failed';end if;
 if not exists(select 1 from public.leaderboard_details('10000000-0000-0000-0000-000000000001',current_date,false) where id=auth.uid() and name='Nouveau nom') then raise exception 'Ranking name stale';end if;
 begin perform public.rename_my_profile(' ');raise exception 'Empty name accepted' using errcode='P0002';exception when raise_exception then null;end;
 begin update public.profiles set display_name='Autre' where id='00000000-0000-0000-0000-000000000003';raise exception 'Direct write allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if (select display_name from public.profiles where id=auth.uid()) is distinct from 'Coureur' then raise exception 'Other name changed';end if;
end$$;
reset role;
set local role anon;
do $$begin
 begin perform public.rename_my_profile('Anon');raise exception 'Anonymous write allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
rollback;

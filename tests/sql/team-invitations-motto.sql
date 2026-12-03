begin;
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000964','Invitations CI',current_date-7,current_date+7,'published');
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000964','10000000-0000-0000-0000-000000000964','Équipe CI','0123456789abcdef0123456789abcdef');
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000964','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000964');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_team_motto('10000000-0000-0000-0000-000000000964',' Ensemble! ');
do $$begin
 if public.my_edition_context('10000000-0000-0000-0000-000000000964')->'team'->>'motto' is distinct from 'Ensemble!' then raise exception 'Motto missing';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000964';j jsonb;begin
 j:=public.team_invitation_preview(c,'0123456789abcdef0123456789abcdef');
 if j->>'motto' is distinct from 'Ensemble!' or (j->>'enrolled')::boolean then raise exception 'Preview wrong';end if;
 if public.team_invitation_preview(c,'invalid') is not null then raise exception 'Invalid invitation';end if;
 begin
  perform public.set_my_team_motto(c,'Invalid');
  raise exception 'Nonmember modified motto' using errcode='P0002';
 exception when raise_exception then null;end;
end$$;
select public.accept_team_invitation('10000000-0000-0000-0000-000000000964','0123456789abcdef0123456789abcdef');
select public.accept_team_invitation('10000000-0000-0000-0000-000000000964','0123456789abcdef0123456789abcdef');
do $$declare c uuid:='10000000-0000-0000-0000-000000000964';t uuid:='30000000-0000-0000-0000-000000000964';begin
 if public.my_edition_context(c)->'team'->>'id' is distinct from t::text then raise exception 'Join failed';end if;
 if public.team_profile(c,t,current_date)->>'motto' is distinct from 'Ensemble!' then raise exception 'Public motto missing';end if;
end$$;
reset role;
rollback;

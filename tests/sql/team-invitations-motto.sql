begin;
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000964','Invitations CI',current_date-7,current_date+7,'published');
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000964','10000000-0000-0000-0000-000000000964','Équipe CI','0123456789abcdef0123456789abcdef');
insert into public.memberships(challenge_id,user_id,team_id) values('10000000-0000-0000-0000-000000000964','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000964');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.set_my_team_identity('10000000-0000-0000-0000-000000000964','flame:gold',' Ensemble! ');
do $$declare c uuid:='10000000-0000-0000-0000-000000000964';begin
 if public.my_edition_context(c)->'team'->>'emblem' is distinct from 'flame:gold' then raise exception 'Identity emblem missing';end if;
 if public.my_team_details(c,current_date)->>'motto' is distinct from 'Ensemble!' then raise exception 'Team details motto missing';end if;
 begin
  perform public.set_my_team_identity(c,'team:neutral',repeat('x',121));
  raise exception 'Invalid motto accepted' using errcode='P0002';
 exception when raise_exception then null;end;
 if public.my_edition_context(c)->'team'->>'emblem' is distinct from 'flame:gold' then raise exception 'Partial identity update';end if;
end$$;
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
-- The cap and existing team membership remain enforced; a failed invitation cannot enroll a user.
update public.challenges set max_team_size=2 where id='10000000-0000-0000-0000-000000000964';
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000965','10000000-0000-0000-0000-000000000964','Autre équipe','1123456789abcdef0123456789abcdef');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 begin
  perform public.accept_team_invitation('10000000-0000-0000-0000-000000000964','1123456789abcdef0123456789abcdef');
  raise exception 'Team transfer accepted' using errcode='P0002';
 exception when raise_exception then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 begin
  perform public.accept_team_invitation('10000000-0000-0000-0000-000000000964','0123456789abcdef0123456789abcdef');
  raise exception 'Full team accepted' using errcode='P0002';
 exception when raise_exception then null;end;
 if public.my_edition_context('10000000-0000-0000-0000-000000000964') is not null then raise exception 'Failed invitation enrolled user';end if;
end$$;
reset role;
update public.challenges set status='closed' where id='10000000-0000-0000-0000-000000000964';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.team_invitation_preview('10000000-0000-0000-0000-000000000964','0123456789abcdef0123456789abcdef') is not null then raise exception 'Closed invitation visible';end if;
 begin
  perform public.set_my_team_motto('10000000-0000-0000-0000-000000000964','Trop tard');
  raise exception 'Closed motto modified' using errcode='P0002';
 exception when raise_exception then null;end;
end$$;
reset role;
rollback;

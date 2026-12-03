begin;
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview) values
 ('10000000-0000-0000-0000-000000000967','Actualité CI',current_date-7,current_date+7,'published','private',false,false);
insert into public.rules(id,challenge_id,label,unit,units_per_point,sort_order) values('20000000-0000-0000-0000-000000000967','10000000-0000-0000-0000-000000000967','Course','km',1,1);
insert into public.memberships(challenge_id,user_id) values('10000000-0000-0000-0000-000000000967','00000000-0000-0000-0000-000000000002');
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values
 ('40000000-0000-0000-0000-000000000967','10000000-0000-0000-0000-000000000967','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000967',current_date,4),
 ('40000000-0000-0000-0000-000000000968','10000000-0000-0000-0000-000000000967','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000967',current_date-1,3);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000967';begin
 begin perform public.event_feed_page(c);raise exception 'Private feed exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.set_feed_reaction(c,'activity:40000000-0000-0000-0000-000000000967','flame');raise exception 'Outsider reacted' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare c uuid:='10000000-0000-0000-0000-000000000967';j jsonb;k jsonb;entry text:='activity:40000000-0000-0000-0000-000000000967';begin
 j:=public.event_feed_page(c,'all',null,null,1);
 if jsonb_array_length(j->'rows')<>1 or j->'next'='null'::jsonb then raise exception 'Pagination missing %',j;end if;
 k:=public.event_feed_page(c,'all',(j->'next'->>'at')::timestamptz,j->'next'->>'id',1);
 if jsonb_array_length(k->'rows')<>1 or k->'rows'->0->>'id'=j->'rows'->0->>'id' then raise exception 'Repeated page';end if;
 if public.set_feed_reaction(c,entry,'flame')->>'flame' is distinct from '1' then raise exception 'Reaction missing';end if;
 if not exists(select 1 from jsonb_array_elements(public.export_my_data()->'reactions') r where r->>'entry_id'=entry and r->>'reaction'='flame') then raise exception 'Reaction not exported';end if;
 if public.set_feed_reaction(c,entry,'clap')->>'flame' is distinct from '0' then raise exception 'Multiple reactions';end if;
 if public.set_feed_reaction(c,entry,null)->>'clap' is distinct from '0' then raise exception 'Reaction not removed';end if;
 if jsonb_array_length(public.event_feed_page(c,'success')->'rows')<>0 then raise exception 'Success filter wrong';end if;
end$$;
reset role;
rollback;

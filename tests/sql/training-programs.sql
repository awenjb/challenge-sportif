-- Test the new event mode without mutating the existing fixtures.
begin;
set local role authenticated;
do $$
declare
 c uuid; duplicate uuid; a uuid; b uuid; rest uuid; future uuid; j jsonb; rows jsonb;
 today date := (now() at time zone 'America/Toronto')::date;
 admin_id uuid := '00000000-0000-0000-0000-000000000001';
 rider uuid := '00000000-0000-0000-0000-000000000002';
 coach uuid := '00000000-0000-0000-0000-000000000003';
begin
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 c:=public.admin_create_program('Programme CI',today-7,today+7,'','public',true);
 perform public.admin_set_event_moderator(c,coach,true,false,false,false,false);
 begin
  perform public.admin_program_set_status(c,'published');
  raise exception 'Empty program published' using errcode='P0002';
 exception when others then if sqlstate='P0002' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',coach::text,true);
 rows:=jsonb_build_array(
  jsonb_build_object('session_date',today-1,'title','Endurance','sport','Vélo','unit','min','target',60),
  jsonb_build_object('session_date',today,'title','Course','sport','Course','unit','km','target',10),
  jsonb_build_object('session_date',today,'title','Repos','is_rest',true),
  jsonb_build_object('session_date',today,'title','Annulée','sport','Vélo','unit','min','target',30,'cancelled',true),
  jsonb_build_object('session_date',today+1,'title','Future','sport','Course','unit','km','target',5));
 j:=public.admin_program_save_sessions(c,rows);
 if (j->>'added')::int<>5 then raise exception 'Import failed %',j;end if;
 j:=public.admin_program_save_sessions(c,rows);
 if (j->>'skipped')::int<>5 then raise exception 'Import repeated %',j;end if;
 begin
  perform public.admin_program_save_sessions(c,jsonb_build_array(
   jsonb_build_object('session_date',today,'title','Rollback','sport','Vélo','unit','min','target',60),
   jsonb_build_object('session_date',today+100,'title','Wrong','sport','Vélo','unit','min','target',60)));
  raise exception 'Invalid import accepted' using errcode='P0002';
 exception when others then if sqlstate='P0002' then raise;end if;end;
 j:=public.admin_program_read(c);
 if jsonb_array_length(j->'sessions')<>5 then raise exception 'Import was not atomic';end if;
 select (s->>'id')::uuid into a from jsonb_array_elements(j->'sessions') s where s->>'title'='Endurance';
 select (s->>'id')::uuid into b from jsonb_array_elements(j->'sessions') s where s->>'title'='Course';
 select (s->>'id')::uuid into rest from jsonb_array_elements(j->'sessions') s where s->>'title'='Repos';
 select (s->>'id')::uuid into future from jsonb_array_elements(j->'sessions') s where s->>'title'='Future';
 begin perform public.admin_program_export(c);raise exception 'Coach exported without permission' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_program_set_status(c,'published');raise exception 'Coach published without permission' using errcode='P0002';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 perform public.admin_program_set_status(c,'published');
 if not exists(select 1 from jsonb_array_elements(public.event_catalog()) x where x->>'id'=c::text and x->>'event_type'='program') then raise exception 'Program missing from catalogue';end if;
 perform set_config('request.jwt.claim.sub',rider::text,true);
 begin perform public.program_read(c);raise exception 'Outsider read schedule' using errcode='P0002';exception when insufficient_privilege then null;end;
 perform public.enroll(c);
 perform public.program_log_activity(c,a,30);
 perform public.program_log_activity(c,b,20);
 begin perform public.program_log_activity(c,rest,1);raise exception 'Rest declared' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.program_log_activity(c,future,1);raise exception 'Future declared' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform public.admin_program_read(c);raise exception 'Participant accessed admin' using errcode='P0002';exception when insufficient_privilege then null;end;
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=rider::text and (r->>'adherence')::numeric=75 and (r->>'planned')::int=2 and (r->>'completed')::int=1) then raise exception 'Incorrect adherence %',j;end if;
 perform public.program_log_activity(c,a,60);
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=rider::text and (r->>'adherence')::numeric=100) then raise exception 'Edit incorrect %',j;end if;
 perform public.program_delete_activity(c,b);
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=rider::text and (r->>'adherence')::numeric=50) then raise exception 'Deletion incorrect %',j;end if;
 if not exists(select 1 from jsonb_array_elements(public.export_my_data()->'program_activities') r where r->>'session_id'=a::text) then raise exception 'Personal export missing declaration';end if;
 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform public.enroll(c);
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=coach::text and (r->>'adherence')::numeric=0) then raise exception 'Missing participant score';end if;
 begin perform public.admin_program_remove_session(c,a);raise exception 'Declared session deleted' using errcode='P0002';exception when others then if sqlstate='P0002' then raise;end if;end;
 perform public.admin_program_set_ranking(c,false);
 if jsonb_array_length(public.program_read(c)->'ranking')<>0 then raise exception 'Hidden ranking exposed';end if;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 j:=public.admin_program_export(c);
 if jsonb_array_length(j->'activities')<>1 then raise exception 'Export incorrect %',j;end if;
 duplicate:=public.admin_duplicate_program(c,'Copie CI',today-7,today+7);
 j:=public.admin_program_read(duplicate);
 if jsonb_array_length(j->'sessions')<>5 or jsonb_array_length(j->'ranking')<>0 then raise exception 'Duplicate copied people or lost sessions';end if;
 perform public.admin_program_set_status(c,'closed');
 perform set_config('request.jwt.claim.sub',rider::text,true);
 begin perform public.program_log_activity(c,a,1);raise exception 'Closed program accepted declaration' using errcode='P0002';exception when insufficient_privilege then null;end;
 if has_table_privilege('authenticated','public.program_sessions','SELECT') or has_table_privilege('authenticated','public.program_activities','SELECT') then raise exception 'Direct table exposure';end if;
end$$;
rollback;

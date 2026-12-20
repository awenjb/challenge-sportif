-- New release constraints, coach permissions and legacy/client separation.
begin;
set local role authenticated;
do $$
declare
 c uuid; session_id uuid; j jsonb;
 today date := (now() at time zone 'America/Toronto')::date;
 admin_id uuid := '00000000-0000-0000-0000-000000000001';
 rider uuid := '00000000-0000-0000-0000-000000000002';
begin
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 c:=public.admin_create_program('Programme durci CI',today-1,today+7,'','public',true);
 -- A change through general event settings cannot expand the calendar out of bounds.
 begin
  perform public.admin_action('edit_challenge',jsonb_build_object('challenge_id',c,'name','Programme durci CI','starts_on',today-1,'ends_on',today+4000,'team_scoring','sum'));
  raise exception 'Excessive calendar accepted' using errcode='P0002';
 exception when check_violation then null;end;
 -- Old administration RPC must not create classic rules in a program.
 begin
  perform public.admin_action('save_rule',jsonb_build_object('challenge_id',c,'label','Course','unit','km','units_per_point',1,'excess_rate',0,'sort_order',1));
  raise exception 'Classic rule accepted in a program' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 begin
  perform public.admin_program_save_sessions(c,jsonb_build_array(
    jsonb_build_object('session_date',today,'starts_at','24:00','title','Invalide','sport','Vélo','unit','min','target',60)
  ));
  raise exception 'Invalid time accepted' using errcode='P0002';
 exception when others then if sqlstate='P0002' then raise;end if;end;
 perform public.admin_program_save_sessions(c,jsonb_build_array(
  jsonb_build_object('session_date',today,'starts_at','12:00','title','Endurance','sport','Vélo','unit','min','target',60)
 ));
 j:=public.admin_program_read(c);
 session_id:=(j->'sessions'->0->>'id')::uuid;
 perform public.admin_program_set_status(c,'published');
 perform set_config('request.jwt.claim.sub',rider::text,true);
 perform public.enroll(c);
 begin
  perform public.create_team(c,'Équipe interdite');
  raise exception 'Classic team accepted in a program' using errcode='P0002';
 exception when insufficient_privilege then null;end;
 perform public.program_log_activity(c,session_id,59.9999);
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=rider::text and (r->>'adherence')::numeric=99.99 and (r->>'completed')::int=0) then
  raise exception 'Partial score displayed as complete: %',j;
 end if;
 perform public.program_log_activity(c,session_id,60);
 j:=public.program_read(c);
 if not exists(select 1 from jsonb_array_elements(j->'ranking') r where r->>'user_id'=rider::text and (r->>'adherence')::numeric=100 and (r->>'completed')::int=1) then
  raise exception 'Fully complete score incorrect: %',j;
 end if;
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 perform public.admin_program_set_status(c,'closed');
 begin
  perform public.admin_program_set_ranking(c,false);
  raise exception 'Ranking visibility changed after closure' using errcode='P0002';
 exception when others then if sqlstate='P0002' then raise;end if;end;
 if not (public.admin_program_read(c)->>'ranking_enabled')::boolean then raise exception 'Closed ranking altered';end if;
 if public.release_schema_version()<>87 then raise exception 'Schema version incorrect';end if;
end$$;
rollback;

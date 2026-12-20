-- Participants receive no future-week session details while the coach's full
-- schedule, personal declarations and adherence remain available.
begin;
set local role authenticated;
do $$
declare
 c uuid; copy_id uuid; later uuid; j jsonb; full_ranking jsonb;
 today date := (now() at time zone 'America/Toronto')::date;
 this_monday date := date_trunc('week', now() at time zone 'America/Toronto')::date;
 sunday date := this_monday+6;
 admin_id uuid := '00000000-0000-0000-0000-000000000001';
 rider uuid := '00000000-0000-0000-0000-000000000002';
 coach uuid := '00000000-0000-0000-0000-000000000003';
begin
 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 c:=public.admin_create_program('Visibilité CI',this_monday-7,sunday+14,'','public',true);
 perform public.admin_set_event_moderator(c,coach,true,false,false,false,false);
 perform public.admin_program_save_sessions(c,jsonb_build_array(
  jsonb_build_object('session_date',this_monday-7,'title','Semaine passée','sport','Vélo','unit','min','target',60),
  jsonb_build_object('session_date',today,'title','Aujourd’hui','sport','Vélo','unit','min','target',60),
  jsonb_build_object('session_date',sunday,'title','Dimanche','sport','Vélo','unit','min','target',45),
  jsonb_build_object('session_date',sunday+1,'title','Lundi prochain','sport','Vélo','unit','min','target',60,'description','PLAN CONFIDENTIEL'),
  jsonb_build_object('session_date',sunday+8,'title','Deuxième semaine future','sport','Vélo','unit','min','target',60)
 ));
 perform public.admin_program_set_status(c,'published');

 perform set_config('request.jwt.claim.sub',rider::text,true);
 perform public.enroll(c);
 j:=public.program_read(c);
 if (j->>'hide_future_weeks')::boolean or jsonb_array_length(j->'sessions')<>5 then
  raise exception 'Program must be fully visible by default: %',j;
 end if;
 full_ranking:=j->'ranking';
 begin
  perform public.admin_program_set_week_visibility(c,true);
  raise exception 'Participant changed week visibility' using errcode='P0002';
 exception when insufficient_privilege then null;end;

 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform public.admin_program_set_week_visibility(c,true);
 j:=public.admin_program_read(c);
 if not (j->>'hide_future_weeks')::boolean or jsonb_array_length(j->'sessions')<>5
   or (j->>'visible_through')::date<>sunday then
  raise exception 'Coach lost full schedule: %',j;
 end if;

 perform set_config('request.jwt.claim.sub',rider::text,true);
 j:=public.program_read(c);
 if not (j->>'hide_future_weeks')::boolean or (j->>'visible_through')::date<>sunday
   or jsonb_array_length(j->'sessions')<>3
   or j::text like '%PLAN CONFIDENTIEL%'
   or exists(select 1 from jsonb_array_elements(j->'sessions') s where (s->>'session_date')::date>sunday) then
  raise exception 'Participant received hidden sessions or lost the current week: %',j;
 end if;
 if j->'ranking' is distinct from full_ranking then raise exception 'Adherence changed when future weeks were hidden';end if;

 perform set_config('request.jwt.claim.sub',admin_id::text,true);
 j:=public.admin_program_export(c);
 if jsonb_array_length(j->'sessions')<>5 then raise exception 'Coach export lost hidden sessions';end if;
 copy_id:=public.admin_duplicate_program(c,'Copie visibilité',this_monday-7,sunday+14);
 if not (public.admin_program_read(copy_id)->>'hide_future_weeks')::boolean then
  raise exception 'Duplicated program lost visibility preference';
 end if;
 later:=public.admin_create_program('Programme ultérieur',sunday+1,sunday+14,'','public',true);
 perform public.admin_program_save_sessions(later,jsonb_build_array(
  jsonb_build_object('session_date',sunday+1,'title','Première séance','sport','Course','unit','km','target',5)
 ));
 perform public.admin_program_set_week_visibility(later,true);
 perform public.admin_program_set_status(later,'published');

 perform set_config('request.jwt.claim.sub',rider::text,true);
 perform public.enroll(later);
 j:=public.program_read(later);
 if jsonb_array_length(j->'sessions')<>0 or (j->>'visible_through')::date<>sunday then
  raise exception 'Program beginning next week leaked its sessions: %',j;
 end if;

 perform set_config('request.jwt.claim.sub',coach::text,true);
 perform public.admin_program_set_week_visibility(c,false);
 perform set_config('request.jwt.claim.sub',rider::text,true);
 j:=public.program_read(c);
 if (j->>'hide_future_weeks')::boolean or jsonb_array_length(j->'sessions')<>5 then
  raise exception 'Full program not restored: %',j;
 end if;
 if public.release_schema_version()<>86 then raise exception 'Schema version incorrect';end if;
end$$;
rollback;

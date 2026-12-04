begin;
set local role anon;
do $$begin if public.release_schema_version() is distinct from 79 then raise exception 'Schema 079 required';end if;end$$;
reset role;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$declare c uuid; t uuid; d uuid; copy uuid; s text;begin
 c:=public.admin_create_from_template('blank','Aviron CI',current_date,current_date+29,'','rowing','','trophy:neutral','public',true,true,true,null,'sum','standard');
 foreach s in array array['standard','signature','chrono','journal'] loop
  perform public.admin_set_event_identity(c,'rowing','',s);
  if not exists(select 1 from public.challenges where id=c and visual_theme='rowing' and visual_style=s) then raise exception 'Aviron style missing';end if;
 end loop;
 t:=public.admin_save_event_template(c,'Aviron CI','',null);
 if public.admin_event_template_defaults(t)->>'visual_theme' is distinct from 'rowing' then raise exception 'Theme missing in snapshot';end if;
 d:=public.admin_create_from_template(t::text,'Aviron clone CI',current_date,current_date+29,'','rowing','','trophy:neutral','public',true,true,true,null,'sum','journal');
 copy:=public.admin_duplicate_event(c,'Aviron duplicate CI',current_date,current_date+29);
 if (select count(*) from public.challenges where id in(d,copy) and visual_theme='rowing' and visual_style='journal')<>2 then raise exception 'Theme lost on cloning';end if;
 begin perform public.admin_set_event_identity(c,'invalid-theme','');raise exception 'Invalid theme accepted' using errcode='P0002';exception when check_violation then null;end;
end$$;
rollback;

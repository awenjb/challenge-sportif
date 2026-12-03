-- 062: balanced weekly sport preset for new editions. Existing editions stay unchanged.
begin;
create or replace function public.balanced_sport_preset()
returns table(label text,unit text,units_per_point numeric,full_rate_limit numeric,sort_order integer)
language sql immutable set search_path='' as $$
 values
 ('Course','km',1::numeric,50::numeric,1),
 ('Natation','m',200::numeric,10000::numeric,2),
 ('Marche','km',1::numeric,30::numeric,3),
 ('Vélo','km',2.5::numeric,125::numeric,4),
 ('Randonnée','km',0.75::numeric,30::numeric,5),
 ('Aviron','km',1.5::numeric,75::numeric,6),
 ('Kayak / canot','min',8::numeric,300::numeric,7),
 ('Ski de fond','min',6::numeric,300::numeric,8),
 ('Ski','min',10::numeric,300::numeric,9),
 ('Raquette','min',8::numeric,300::numeric,10),
 ('Patinage','min',8::numeric,300::numeric,11),
 ('Escalade','min',8::numeric,300::numeric,12),
 ('Musculation','min',8::numeric,300::numeric,13),
 ('Entraînement en circuit','min',5::numeric,300::numeric,14),
 ('Corde à sauter','min',4::numeric,120::numeric,15),
 ('Arts martiaux','min',6::numeric,300::numeric,16),
 ('Push-ups','rép.',40::numeric,600::numeric,17),
 ('Squats','rép.',60::numeric,900::numeric,18),
 ('Fentes','rép.',40::numeric,600::numeric,19),
 ('Burpees','rép.',20::numeric,300::numeric,20),
 ('Planche','min',2::numeric,30::numeric,21),
 ('Hockey','min',6::numeric,300::numeric,22),
 ('Basketball','min',6::numeric,300::numeric,23),
 ('Soccer','min',6::numeric,300::numeric,24),
 ('Volleyball','min',8::numeric,300::numeric,25),
 ('Tennis','min',6::numeric,300::numeric,26),
 ('Badminton','min',6::numeric,300::numeric,27),
 ('Danse','min',8::numeric,300::numeric,28),
 ('Pilates','min',10::numeric,300::numeric,29),
 ('Yoga','min',12::numeric,300::numeric,30),
 ('Étirements','min',15::numeric,300::numeric,31),
 ('Intensité faible','min',12::numeric,300::numeric,32),
 ('Intensité modérée','min',6::numeric,300::numeric,33),
 ('Intensité élevée','min',4::numeric,300::numeric,34)
$$;
revoke execute on function public.balanced_sport_preset() from public,anon,authenticated;
create or replace function public.admin_create_edition_v3(p_name text,p_start date,p_end date,p_description text,p_sport_preset text,p_personal_successes boolean,p_team_successes boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; extra_rate numeric;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_sport_preset is null or p_sport_preset not in ('balanced','classic','none') then raise exception 'Barème initial invalide';end if;
 c:=public.admin_create_edition_v2(p_name,p_start,p_end,p_description,p_sport_preset<>'none',p_personal_successes,p_team_successes);
 if p_sport_preset<>'none' then
  extra_rate:=case when p_sport_preset='balanced' then 0.5 else 0 end;
  -- Preserve original rule IDs, so the default sport-specific achievements still reference the right rules.
  update public.rules r set unit=v.unit,units_per_point=v.units_per_point,full_rate_limit=v.full_rate_limit,excess_rate=extra_rate,second_rate_limit=null,final_rate=extra_rate,weekly_points_cap=null,rounding='none',sort_order=v.sort_order
  from public.balanced_sport_preset() v where r.challenge_id=c and r.label=v.label;
  insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,second_rate_limit,final_rate,weekly_points_cap,rounding,sort_order)
  select c,v.label,v.unit,v.units_per_point,v.full_rate_limit,extra_rate,null,extra_rate,null,'none',v.sort_order from public.balanced_sport_preset() v
  where not exists(select 1 from public.rules r where r.challenge_id=c and r.label=v.label);
 end if;
 return c;
end$$;
revoke execute on function public.admin_create_edition_v3(text,date,date,text,text,boolean,boolean) from public,anon,authenticated;
grant execute on function public.admin_create_edition_v3(text,date,date,text,text,boolean,boolean) to authenticated;
notify pgrst,'reload schema';
commit;

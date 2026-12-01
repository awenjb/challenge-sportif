-- 008: Rowing distance defaults; apply after 007. Other Kinovember-inspired defaults unchanged.
-- Only future newly created editions are affected; no existing rules updated.
begin;
create or replace function public.admin_create_challenge(p_name text,p_start date,p_end date) returns uuid language plpgsql security definer set search_path='' as $$declare c uuid;begin if not public.is_admin() then raise exception 'Accès refusé';end if;insert into public.challenges(name,starts_on,ends_on) values(trim(p_name),p_start,p_end) returning id into c;insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,sort_order) select c,v.* from (values
  ('Course','km',1::numeric,75::numeric,1),
  ('Natation','m',250,15000,2),
  ('Marche','km',2,25,3),
  ('Vélo','km',3,300,4),
  ('Randonnée','km',0.5,50,5),
  ('Push-ups','rép.',40,600,6),
  ('Squats','rép.',80,1200,7),
  ('Fentes','rép.',60,900,8),
  ('Burpees','rép.',20,300,9),
  ('Planche','min',2,30,10),
  ('Aviron','km',2,100,11),
  ('Escalade','min',8,300,12),
  ('Étirements','min',12,300,13),
  ('Yoga','min',12,300,14),
  ('Entraînement en circuit','min',6,300,15),
  ('Musculation','min',8,300,16),
  ('Patinage','min',8,300,17),
  ('Ski','min',8,300,18),
  ('Intensité faible','min',12,300,19),
  ('Intensité modérée','min',8,300,20),
  ('Intensité élevée','min',6,300,21)
 ) v;return c;end$$;
notify pgrst,'reload schema';
commit;

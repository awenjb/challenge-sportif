insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000001','admin@example.test','{"display_name":"Admin"}'),
 ('00000000-0000-0000-0000-000000000002','rider@example.test','{"display_name":"Cycliste"}'),
 ('00000000-0000-0000-0000-000000000003','runner@example.test','{"display_name":"Coureur"}');
insert into public.admins values('00000000-0000-0000-0000-000000000001');
insert into public.challenges(id,name,starts_on,ends_on,status) values('10000000-0000-0000-0000-000000000001','Historique',current_date-30,current_date+30,'published');
insert into public.rules(id,challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Vélo','km',3,300,0,1);
insert into public.teams(id,challenge_id,name,invite_code) values('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Équipe 1','team1');
insert into public.memberships values('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000001');
insert into public.activities(id,challenge_id,user_id,rule_id,activity_date,quantity) values('40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001',(now() at time zone 'America/Toronto')::date,60);

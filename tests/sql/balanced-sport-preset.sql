begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.balanced',public.admin_create_edition_v3('Barème équilibré CI',current_date,current_date+30,'','balanced',true,true)::text,true);
select set_config('test.classic',public.admin_create_edition_v3('Barème classique CI',current_date,current_date+30,'','classic',false,false)::text,true);
select set_config('test.empty',public.admin_create_edition_v3('Sans barème CI',current_date,current_date+30,'','none',false,false)::text,true);
do $$declare c uuid:=current_setting('test.balanced')::uuid;cl uuid:=current_setting('test.classic')::uuid;j jsonb;r public.rules%rowtype;begin
 if (select count(*) from public.rules where challenge_id=c)<>34 or (select count(distinct label) from public.rules where challenge_id=c)<>34 then raise exception 'Missing or duplicate sports';end if;
 if exists(select 1 from public.rules where challenge_id=c and (full_rate_limit is null or full_rate_limit<=0 or excess_rate<>0.5 or second_rate_limit is not null or weekly_points_cap is not null or rounding<>'none')) then raise exception 'Bad quota settings';end if;
 if (select count(*) from public.rules where challenge_id=cl)<>34 or exists(select 1 from public.rules where challenge_id=cl and (excess_rate<>0 or final_rate<>0 or full_rate_limit is null or second_rate_limit is not null or weekly_points_cap is not null)) then raise exception 'Classic preset incorrect';end if;
 if exists(select 1 from public.rules b left join public.rules a on a.challenge_id=cl and a.label=b.label where b.challenge_id=c and (a.id is null or (a.unit,a.units_per_point,a.full_rate_limit) is distinct from (b.unit,b.units_per_point,b.full_rate_limit))) then raise exception 'Presets must share rates and quotas';end if;
 if not exists(select 1 from public.rules where challenge_id=c and label='Marche' and full_rate_limit=30) then raise exception 'Walking quota incorrect';end if;
 if exists(select 1 from public.rules where challenge_id=current_setting('test.empty')::uuid) then raise exception 'Empty preset ignored';end if;
 if (select count(*) from public.rules where challenge_id='10000000-0000-0000-0000-000000000001')<>1 then raise exception 'Existing edition changed';end if;
 j:=public.admin_successes(c);
 if jsonb_array_length(j)<>22 or not exists(select 1 from jsonb_array_elements(j) e join public.rules sr on sr.id=(e->>'rule_id')::uuid where e->>'title'='Ça rame!' and sr.challenge_id=c and sr.label='Aviron') then raise exception 'Default successes not preserved';end if;
end$$;
reset role;
do $$declare c uuid:=current_setting('test.balanced')::uuid;cl uuid:=current_setting('test.classic')::uuid;r public.rules%rowtype;begin
 select * into r from public.rules where challenge_id=c and label='Course';
 if public.compute_rule_points(60,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)<>55 then raise exception 'Over-quota scoring incorrect';end if;
 select * into r from public.rules where challenge_id=cl and label='Course';
 if public.compute_rule_points(60,r.units_per_point,r.full_rate_limit,r.excess_rate,r.second_rate_limit,r.final_rate,r.weekly_points_cap,r.rounding)<>50 then raise exception 'Classic over-quota scoring incorrect';end if;
 if public.compute_rule_points(50,1,30,0.5,null,0.5,null,'none')<>40 then raise exception 'Walking scoring incorrect';end if;
end$$;
rollback;

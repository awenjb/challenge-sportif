begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.feed_c','10000000-0000-0000-0000-000000000001',true);
select set_config('test.feed_d',(now() at time zone 'America/Toronto')::date::text,true);
select public.admin_save_success(current_setting('test.feed_c')::uuid,null,'Premier sport','','personal','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','sport-bike:gold');
select public.admin_save_success(current_setting('test.feed_c')::uuid,null,'Tous sportifs','','team','first_activity',null,1,current_date-14,current_date+7,array[1,2,3,4,5,6,7]::smallint[],'once','team:silver');
select public.admin_create_progress_bonus(current_setting('test.feed_c')::uuid,'Challenge collectif','team_points',1,10,current_date-14,current_date+7,'once',false,false);
select set_config('test.feed_qr',public.admin_create_bonus(current_setting('test.feed_c')::uuid,'QR feed','',5,current_date-1,current_date+1)::text,true);
select set_config('test.feed_token',(select b->>'token' from jsonb_array_elements(public.admin_bonus_list(current_setting('test.feed_c')::uuid)) b where b->>'id'=current_setting('test.feed_qr')),true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.enroll(current_setting('test.feed_c')::uuid);
-- Other team/no team entry must not be visible.
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.feed_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',current_setting('test.feed_d')::date,3);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed_c')::uuid,current_date);
 if jsonb_array_length(j->'activity_feed')<>2 or exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'user_id' is distinct from auth.uid()::text) then raise exception 'Solo feed leak: %',j;end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed_c')::uuid,current_date);
 if jsonb_array_length(j->'activity_feed')<>2 then raise exception 'Wrong team feed: %',j;end if;
 if exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'occurred_at' is not null) then raise exception 'Historical timestamp fabricated';end if;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
select public.join_team(current_setting('test.feed_c')::uuid,'team1');
select public.claim_bonus(current_setting('test.feed_token')::uuid);
do $$declare c uuid:=current_setting('test.feed_c')::uuid;j jsonb;stamp timestamptz;aid uuid;begin
 j:=public.my_dashboard_summary(c,current_date);
 if jsonb_array_length(j->'activity_feed')<>7 then raise exception 'Feed missing entries: %',j;end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='team_honor')<>1 then raise exception 'Team success duplicate or missing: %',j;end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='team_bonus')<>1 then raise exception 'Collective bonus duplicate or missing: %',j;end if;
 if not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='bonus' and e->>'label'='QR feed' and e->>'occurred_at' is not null) then raise exception 'QR time missing';end if;
 select id,submitted_at into aid,stamp from public.activities where challenge_id=c and user_id=auth.uid();
 if stamp is null then raise exception 'Missing new submission timestamp';end if;
 update public.activities set quantity=6,submitted_at='2000-01-01' where id=aid;
 if (select submitted_at from public.activities where id=aid) is distinct from stamp then raise exception 'Submission timestamp changed';end if;
 begin perform public.scoped_activity_feed(c,auth.uid());raise exception 'Private feed exposed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
-- Add enough submissions to push all date-only entries below the raw top ten.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select public.admin_save_success(current_setting('test.feed_c')::uuid,null,'Faire 10 activités','','personal','activity_count',null,10,current_setting('test.feed_d')::date-14,current_setting('test.feed_d')::date+7,array[1,2,3,4,5,6,7]::smallint[],'once','trophy:gold');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity,submitted_at)
select current_setting('test.feed_c')::uuid,auth.uid(),'20000000-0000-0000-0000-000000000001',current_setting('test.feed_d')::date,3,'2000-01-01'::timestamptz from generate_series(1,12);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.feed_c')::uuid,current_date);
 if jsonb_array_length(j->'activity_feed')<>10 then raise exception 'Ten entry limit failed: %',j;end if;
 if not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind' in ('honor','team_honor') and e->>'occurred_at' is null) then raise exception 'Recent honor displaced: %',j;end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind'<>'activity')<>2 then raise exception 'Two reward slots failed: %',j;end if;
 if (select count(distinct e->>'id') from jsonb_array_elements(j->'activity_feed') e)<>10 then raise exception 'Duplicate feed rows';end if;
 if exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='activity' and (e->>'occurred_at')::timestamptz<'2020-01-01'::timestamptz) then raise exception 'Forged timestamp';end if;
 if not exists(select 1 from jsonb_array_elements(public.export_my_data()->'activities') a where a->>'submitted_at' is not null) then raise exception 'Export missing submission times';end if;
end$$;
rollback;

-- Exact user scenario, only one ordinary honor; an old reward must not take a reserved slot.
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
select set_config('test.ten_c',public.admin_create_edition('Feed ten CI',current_date-20,current_date+7,'')::text,true);
select set_config('test.ten_r',(select id::text from public.rules where challenge_id=current_setting('test.ten_c')::uuid and label='Marche'),true);
select set_config('test.ten_d',(now() at time zone 'America/Toronto')::date::text,true);
select public.admin_save_success(current_setting('test.ten_c')::uuid,null,'Faire 10 activités','','personal','activity_count',null,10,current_setting('test.ten_d')::date,current_setting('test.ten_d')::date+1,array[1,2,3,4,5,6,7]::smallint[],'once','trophy');
select public.admin_save_success(current_setting('test.ten_c')::uuid,null,'Ancien succès','','personal','first_activity',null,1,current_setting('test.ten_d')::date-15,current_setting('test.ten_d')::date-8,array[1,2,3,4,5,6,7]::smallint[],'once','star');
select public.admin_set_status(current_setting('test.ten_c')::uuid,'published');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
select public.enroll(current_setting('test.ten_c')::uuid);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) values(current_setting('test.ten_c')::uuid,auth.uid(),current_setting('test.ten_r')::uuid,current_setting('test.ten_d')::date-9,1);
insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity)
select current_setting('test.ten_c')::uuid,auth.uid(),current_setting('test.ten_r')::uuid,current_setting('test.ten_d')::date,1 from generate_series(1,10);
do $$declare j jsonb;begin
 j:=public.my_dashboard_summary(current_setting('test.ten_c')::uuid,current_date);
 if jsonb_array_length(j->'activity_feed')<>10 or not exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'label'='Faire 10 activités' and e->>'kind'='honor' and e->>'occurred_at' is null) then raise exception '10 activity success missing: %',j;end if;
 if exists(select 1 from jsonb_array_elements(j->'activity_feed') e where e->>'label'='Ancien succès') then raise exception 'Old reward kept by reservation';end if;
 if (select count(*) from jsonb_array_elements(j->'activity_feed') e where e->>'kind'='activity')<>9 then raise exception 'Unused reserved slot did not return to activities';end if;
end$$;
rollback;

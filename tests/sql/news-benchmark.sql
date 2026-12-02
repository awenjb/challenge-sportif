-- Synthetic benchmark, transaction rolls back; run before and after 048.
begin;
create temp table news_users(idx int primary key,id uuid);
insert into news_users select n,gen_random_uuid() from generate_series(1,500)n;
insert into auth.users(id,email,raw_user_meta_data) select id,'news-'||idx||'@example.test',jsonb_build_object('display_name','News '||idx) from news_users;
do $$
declare c uuid;r uuid;u uuid;d date:=(now() at time zone 'America/Toronto')::date-20;started timestamptz;feed_ms numeric;dashboard_ms numeric;j jsonb;h jsonb;
begin
 insert into public.challenges(name,starts_on,ends_on,status) values('News benchmark',d,d+25,'published') returning id into c;
 insert into public.rules(challenge_id,label,unit,units_per_point,full_rate_limit,excess_rate,sort_order) values(c,'Vélo','km',3,300,0,1) returning id into r;
 insert into public.teams(challenge_id,name) select c,'News team '||n from generate_series(1,100)n;
 insert into public.memberships(challenge_id,user_id,team_id) select c,u.id,t.id from news_users u join public.teams t on t.challenge_id=c and t.name='News team '||((u.idx-1)/5+1);
 insert into public.activities(challenge_id,user_id,rule_id,activity_date,quantity) select c,u.id,r,d+n,60 from news_users u cross join generate_series(0,19)n;
 insert into public.automatic_bonuses(challenge_id,title,criterion,threshold,points,starts_on,ends_on,frequency) values(c,'Weekly','weekly_days',3,5,d,d+25,'daily'),(c,'Team','team_points',5,10,d,d+25,'daily');
 insert into public.event_successes(challenge_id,title,scope,criterion,threshold,starts_on,ends_on,frequency,icon) values(c,'Bonus pro','personal','bonus_count',2,d,d+25,'once','trophy'),(c,'Team bonus pro','team','bonus_count',2,d,d+25,'once','team'),(c,'Quotas','personal','quota_count',1,d,d+25,'once','star'),(c,'Days','team','weekly_days',3,d,d+25,'weekly','team');
 select id into u from news_users where idx=1;
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform public.my_dashboard_summary(c,d);
 started:=clock_timestamp();
 perform public.scoped_activity_feed(c,u) from generate_series(1,10);
 feed_ms:=100*extract(epoch from clock_timestamp()-started);
 started:=clock_timestamp();
 perform public.my_dashboard_summary(c,d) from generate_series(1,10);
 dashboard_ms:=100*extract(epoch from clock_timestamp()-started);
 j:=public.my_dashboard_summary(c,d);h:=public.participant_profile(c,u,d,0);
 if jsonb_array_length(j->'activity_feed')<>6 or (j->>'bonus_total')::numeric is distinct from (h->>'bonus_total')::numeric or j->'honors' is distinct from (select coalesce(jsonb_agg(to_jsonb(a) order by a.activity_date desc,a.label,a.id),'[]'::jsonb) from (select * from public.scoped_successes(c,u) order by activity_date desc,label,id limit 3)a) then raise exception 'News benchmark results differ';end if;
 raise notice 'NEWS_BENCHMARK users=500 activities=10000 feed_ms=% dashboard_warm_ms=%',round(feed_ms,2),round(dashboard_ms,2);
end$$;
rollback;

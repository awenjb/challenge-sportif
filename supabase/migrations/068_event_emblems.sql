-- 068: event emblems and public lifecycle labels.
begin;
alter table public.challenges add column if not exists emblem text not null default 'trophy:neutral';
alter table public.challenges drop constraint if exists challenges_emblem_check;
alter table public.challenges add constraint challenges_emblem_check check(
 emblem in ('trophy','star','team','activity','bolt','check') or (
 split_part(emblem,':',1) in ('trophy','star','team','activity','bolt','check','medal','flame','target','heart','crown','flag','shield','diamond','clock','calendar','sun','mountain','compass','sparkles','gift','laurel','rocket','finish','droplet','flame-double','waves','snowflake','sunrise','moon','hourglass','infinity','footprints','trend-up','handshake','battery','sport-bike','sport-run','sport-swim','sport-walk','sport-hike','sport-row','sport-strength','sport-plank','sport-squat','sport-stretch','sport-climb','sport-yoga','sport-circuit','sport-skate','sport-ski','sport-pushup','sport-lunge','sport-burpee','sport-light','sport-moderate','sport-high')
 and split_part(emblem,':',2) in ('neutral','bronze','silver','gold','sapphire','ruby','emerald','amethyst','rose-quartz')
 and emblem=split_part(emblem,':',1)||':'||split_part(emblem,':',2)
 ));
create or replace function public.admin_set_event_emblem(p_challenge uuid,p_emblem text) returns text
language plpgsql security definer set search_path='' as $$
begin
 if not public.can_manage_event(p_challenge) then raise exception 'Accès refusé' using errcode='42501';end if;
 update public.challenges set emblem=p_emblem where id=p_challenge and not archived;
 if not found then raise exception 'Événement non modifiable';end if;
 return p_emblem;
end$$;
revoke execute on function public.admin_set_event_emblem(uuid,text) from public,anon,authenticated;
grant execute on function public.admin_set_event_emblem(uuid,text) to authenticated;
create or replace function public.event_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'outsider_preview',c.outsider_preview,'registration_open',c.registration_open,'status',c.status,'participant_count',(select count(*) from public.memberships m where m.challenge_id=c.id)) order by c.starts_on,c.id),'[]'::jsonb)
 from public.challenges c where c.listed and not c.archived and c.status in ('published','closed')
$$;
create or replace function public.event_invitation_preview(p_event uuid,p_code text) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',c.id,'name',c.name,'emblem',c.emblem,'description',c.description,'starts_on',c.starts_on,'ends_on',c.ends_on,
 'access_mode',c.access_mode,'enrolled',exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()))
 from public.challenges c left join public.event_invitation_codes i on i.challenge_id=c.id
 where public.app_active() and c.status='published' and not c.archived and
 (exists(select 1 from public.memberships m where m.challenge_id=c.id and m.user_id=auth.uid()) or (c.registration_open and c.ends_on>=(now() at time zone 'America/Toronto')::date))
 and ((c.access_mode='public' and c.id=p_event) or (c.access_mode='private' and i.code=lower(btrim(p_code)) and (p_event is null or c.id=p_event)))
$$;
create or replace function public.admin_duplicate_event(p_challenge uuid,p_name text,p_start date,p_end date) returns uuid
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid; new_rule uuid; r public.rules%rowtype;
  tbl text; b jsonb; col text; mapped jsonb; ids jsonb:='{}'::jsonb; shifted_start date; shifted_end date;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start then raise exception 'Nom ou période invalide';end if;
 select * into c from public.challenges where id=p_challenge for share;
 if not found then raise exception 'Événement introuvable';end if;
 insert into public.challenges(name,description,starts_on,ends_on,max_team_size,team_scoring,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit,group_bonus_featured,access_mode,listed,outsider_preview,registration_open,emblem)
 values(btrim(p_name),c.description,p_start,p_end,c.max_team_size,c.team_scoring,c.group_bonus_points,c.group_bonus_min_members,c.group_bonus_weekly_limit,c.group_bonus_featured,c.access_mode,c.listed,c.outsider_preview,c.registration_open,c.emblem)
 returning id into new_id;
 if c.access_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id);end if;
 for r in select * from public.rules where challenge_id=p_challenge order by sort_order,id loop
  new_rule:=gen_random_uuid();
  insert into public.rules select (jsonb_populate_record(null::public.rules,to_jsonb(r)||jsonb_build_object('id',new_rule,'challenge_id',new_id))).*;
  ids:=ids||jsonb_build_object(r.id::text,new_rule);
 end loop;
 foreach tbl in array array['automatic_bonuses','bonus_events','event_successes','collective_bonuses'] loop
  for b in execute format('select to_jsonb(x) from public.%I x where challenge_id=$1',tbl) using p_challenge loop
   shifted_start:=greatest(p_start,p_start+((b->>'starts_on')::date-c.starts_on));
   shifted_end:=case when (b->>'ends_on')::date=c.ends_on then p_end else least(p_end,p_start+((b->>'ends_on')::date-c.starts_on)) end;
   -- A shorter duplicate has no dates for rewards outside the new period.
   if shifted_start>shifted_end then continue;end if;
   b:=b||jsonb_build_object('id',gen_random_uuid(),'challenge_id',new_id,'starts_on',shifted_start,'ends_on',shifted_end);
   if b ? 'rule_id' and b->>'rule_id' is not null then
    if not (ids ? (b->>'rule_id')) then raise exception 'Barème de récompense introuvable';end if;
    b:=b||jsonb_build_object('rule_id',ids->(b->>'rule_id'));
   end if;
   foreach col in array array['required_rule_ids','selected_rule_ids'] loop
    if b ? col then
     select coalesce(jsonb_agg(ids->e.id order by e.ord),'[]'::jsonb) into mapped from jsonb_array_elements_text(b->col) with ordinality e(id,ord);
     if exists(select 1 from jsonb_array_elements(mapped) v where v='null'::jsonb) then raise exception 'Barème de récompense introuvable';end if;
     b:=b||jsonb_build_object(col,mapped);
    end if;
   end loop;
   if b ? 'token' then b:=b||jsonb_build_object('token',gen_random_uuid());end if;
   if b ? 'created_at' then b:=b||jsonb_build_object('created_at',now());end if;
   execute format('insert into public.%I select (jsonb_populate_record(null::public.%I,$1)).*',tbl,tbl) using b;
  end loop;
 end loop;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'duplicate_event',new_id::text,jsonb_build_object('challenge_id',p_challenge,'new_challenge_id',new_id));
 return new_id;
end$$;
notify pgrst,'reload schema';
commit;

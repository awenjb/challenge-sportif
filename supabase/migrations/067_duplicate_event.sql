-- 067: duplicate configuration, not participants or historical data.
begin;
create or replace function public.admin_duplicate_event(p_challenge uuid,p_name text,p_start date,p_end date) returns uuid
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid; new_rule uuid; r public.rules%rowtype;
  tbl text; b jsonb; col text; mapped jsonb; ids jsonb:='{}'::jsonb; shifted_start date; shifted_end date;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start then raise exception 'Nom ou période invalide';end if;
 select * into c from public.challenges where id=p_challenge for share;
 if not found then raise exception 'Événement introuvable';end if;
 insert into public.challenges(name,description,starts_on,ends_on,max_team_size,team_scoring,group_bonus_points,group_bonus_min_members,group_bonus_weekly_limit,group_bonus_featured,access_mode,listed,outsider_preview,registration_open)
 values(btrim(p_name),c.description,p_start,p_end,c.max_team_size,c.team_scoring,c.group_bonus_points,c.group_bonus_min_members,c.group_bonus_weekly_limit,c.group_bonus_featured,c.access_mode,c.listed,c.outsider_preview,c.registration_open)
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
revoke execute on function public.admin_duplicate_event(uuid,text,date,date) from public,anon,authenticated;
grant execute on function public.admin_duplicate_event(uuid,text,date,date) to authenticated;
notify pgrst,'reload schema';
commit;

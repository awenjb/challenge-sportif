-- 078: edit/delete bonus definitions without bypassing organizer permissions.
begin;
-- Administrative listing includes disabled rules and drafts for authorized moderators,
-- without computing participant-specific earned awards.
create or replace function public.admin_automatic_bonus_list(p_challenge uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not organizer_private.allowed(p_challenge,'rewards') then raise exception 'Accès refusé' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(b)||jsonb_build_object('sport',r.label,'unit',r.unit) order by b.starts_on,b.title,b.id) from public.automatic_bonuses b left join public.rules r on r.id=b.rule_id and r.challenge_id=b.challenge_id where b.challenge_id=p_challenge),'[]'::jsonb);
end$$;
revoke all on function public.admin_automatic_bonus_list(uuid) from public,anon,authenticated;
grant execute on function public.admin_automatic_bonus_list(uuid) to authenticated;
create or replace function public.admin_edit_qr_bonus(p_challenge uuid,p_id uuid,p_title text,p_description text,p_points numeric,p_start date,p_end date) returns void
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not organizer_private.allowed(p_challenge,'rewards') then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'Période hors de l’édition';end if;
 -- Existing claims store their awarded points and dates independently.
 update public.bonus_events set title=btrim(p_title),description=coalesce(p_description,''),points=p_points,starts_on=p_start,ends_on=p_end where id=p_id and challenge_id=p_challenge;
 if not found then raise exception 'Bonus introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'edit_qr_bonus',p_id::text,jsonb_build_object('challenge_id',p_challenge));
end$$;
create or replace function public.admin_edit_automatic_bonus(p_challenge uuid,p_id uuid,p_title text,p_criterion text,p_rule uuid,p_min_quantity numeric,p_threshold numeric,p_points numeric,p_start date,p_end date,p_weekdays smallint[],p_frequency text,p_selected_rules uuid[],p_show_team_progress boolean,p_show_profile_progress boolean) returns void
language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not organizer_private.allowed(p_challenge,'rewards') then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 if p_start is null or p_end is null or p_start<c.starts_on or p_end>c.ends_on or p_end<p_start then raise exception 'Période hors de l’édition';end if;
 if p_criterion is null or p_criterion not in ('activity','weekly_days','streak','team_points','weekly_diversity','daily_diversity','event_diversity','weekly_points','weekly_quotas','half_quotas','selected_count') then raise exception 'Critère inconnu';end if;
 if p_rule is not null and not exists(select 1 from public.rules where id=p_rule and challenge_id=p_challenge) then raise exception 'Sport invalide';end if;
 update public.automatic_bonuses set title=btrim(p_title),criterion=p_criterion,rule_id=case when p_criterion='activity' then p_rule end,min_quantity=case when p_criterion='activity' and p_rule is not null then p_min_quantity else 0 end,threshold=case when p_criterion='activity' then 1 else p_threshold end,points=p_points,starts_on=p_start,ends_on=p_end,weekdays=case when p_criterion='activity' then p_weekdays else array[1,2,3,4,5,6,7]::smallint[] end,frequency=p_frequency,selected_rule_ids=case when p_criterion='selected_count' then coalesce(p_selected_rules,'{}'::uuid[]) else '{}'::uuid[] end,show_team_progress=coalesce(p_show_team_progress,false) and p_criterion='team_points',show_profile_progress=coalesce(p_show_profile_progress,false) and p_criterion='streak' where id=p_id and challenge_id=p_challenge;
 if not found then raise exception 'Bonus introuvable';end if;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'edit_automatic_bonus',p_id::text,jsonb_build_object('challenge_id',p_challenge));
end$$;
create or replace function public.admin_delete_bonus_definition(p_challenge uuid,p_id uuid,p_kind text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not organizer_private.allowed(p_challenge,'rewards') then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.challenges where id=p_challenge and not archived and status in ('draft','published') for share;
 if not found then raise exception 'Édition non modifiable';end if;
 case p_kind
 when 'qr' then delete from public.bonus_events where id=p_id and challenge_id=p_challenge;
 when 'automatic' then delete from public.automatic_bonuses where id=p_id and challenge_id=p_challenge;
 when 'collective' then delete from public.collective_bonuses where id=p_id and challenge_id=p_challenge;
 else raise exception 'Type de bonus inconnu';
 end case;
 if not found then raise exception 'Bonus introuvable';end if;
 -- Claims cascade for QR; dynamic awards are recomputed from their definitions.
 perform public.invalidate_ranking_cache(p_challenge);
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'delete_bonus_definition',p_id::text,jsonb_build_object('challenge_id',p_challenge,'kind',p_kind));
end$$;
revoke all on function public.admin_edit_qr_bonus(uuid,uuid,text,text,numeric,date,date),public.admin_edit_automatic_bonus(uuid,uuid,text,text,uuid,numeric,numeric,numeric,date,date,smallint[],text,uuid[],boolean,boolean),public.admin_delete_bonus_definition(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.admin_edit_qr_bonus(uuid,uuid,text,text,numeric,date,date),public.admin_edit_automatic_bonus(uuid,uuid,text,text,uuid,numeric,numeric,numeric,date,date,smallint[],text,uuid[],boolean,boolean),public.admin_delete_bonus_definition(uuid,uuid,text) to authenticated;
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 78 $$;
notify pgrst,'reload schema';
commit;

-- 086: release training schedules a week at a time, optionally.
-- The participant RPC applies the visibility boundary on the server.
begin;
alter table public.challenges
  add column if not exists program_hide_future_weeks boolean not null default false;

-- The sport calendar uses Toronto local dates and weeks begin on Monday.
create or replace function training_private.visible_through(p_end date,p_hide boolean)
returns date language sql stable set search_path='' as $$
 select case when p_hide
   then least(p_end,date_trunc('week',now() at time zone 'America/Toronto')::date+6)
   else p_end end
$$;
revoke all on function training_private.visible_through(date,boolean) from public,anon,authenticated;

create or replace function public.admin_program_set_week_visibility(p_challenge uuid,p_hide boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform training_private.manage(p_challenge);
 if p_hide is null then raise exception 'Option invalide';end if;
 update public.challenges set program_hide_future_weeks=p_hide where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail)
 values(auth.uid(),'program_week_visibility',p_challenge::text,
  jsonb_build_object('challenge_id',p_challenge,'hide_future_weeks',p_hide));
end$$;
revoke all on function public.admin_program_set_week_visibility(uuid,boolean) from public,anon,authenticated;
grant execute on function public.admin_program_set_week_visibility(uuid,boolean) to authenticated;

create or replace function public.program_read(p_challenge uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.challenges%rowtype; cutoff date;
begin
 if not training_private.can_read(p_challenge,false) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge;
 cutoff:=training_private.visible_through(c.ends_on,c.program_hide_future_weeks);
 return jsonb_build_object(
  'today',(now() at time zone 'America/Toronto')::date,
  'ranking_enabled',c.program_ranking_enabled,
  'hide_future_weeks',c.program_hide_future_weeks,
  'visible_through',cutoff,
  'sessions',coalesce((
   select jsonb_agg(to_jsonb(s)||jsonb_build_object('quantity',a.quantity,'declared_at',a.updated_at)
      order by s.session_date,s.starts_at nulls last,s.id)
   from public.program_sessions s
   left join public.program_activities a on a.session_id=s.id and a.user_id=auth.uid()
   where s.challenge_id=p_challenge and s.session_date<=cutoff
  ),'[]'::jsonb),
  'ranking',case when c.program_ranking_enabled then coalesce((
    select jsonb_agg(to_jsonb(x)) from training_private.results(p_challenge) x
  ),'[]'::jsonb) else '[]'::jsonb end
 );
end$$;

-- Staff can always read, edit and export the complete schedule. The cutoff is
-- included only as metadata so the coach knows what participants can see.
create or replace function public.admin_program_read(p_challenge uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not training_private.can_read(p_challenge,true) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge;
 return jsonb_build_object(
  'today',(now() at time zone 'America/Toronto')::date,
  'ranking_enabled',c.program_ranking_enabled,
  'hide_future_weeks',c.program_hide_future_weeks,
  'visible_through',training_private.visible_through(c.ends_on,c.program_hide_future_weeks),
  'sessions',coalesce((
   select jsonb_agg(to_jsonb(s)||jsonb_build_object('locked',exists(
     select 1 from public.program_activities a where a.session_id=s.id
   )) order by s.session_date,s.starts_at nulls last,s.id)
   from public.program_sessions s where s.challenge_id=p_challenge
  ),'[]'::jsonb),
  'ranking',coalesce((select jsonb_agg(to_jsonb(x)) from training_private.results(p_challenge) x),'[]'::jsonb),
  'can_export',organizer_private.allowed(p_challenge,'exports')
 );
end$$;

-- Preserve the coach's visibility preference when duplicating the program.
create or replace function public.admin_duplicate_program(p_challenge uuid,p_name text,p_start date,p_end date)
returns uuid language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype; new_id uuid;
begin
 if not public.is_admin() then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into c from public.challenges where id=p_challenge and event_type='program' for share;
 if not found then raise exception 'Programme introuvable';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 or p_start is null or p_end is null or p_end<p_start or p_end-p_start>3660 then raise exception 'Nom ou période invalide';end if;
 insert into public.challenges(name,description,starts_on,ends_on,access_mode,listed,outsider_preview,registration_open,emblem,visual_theme,visual_style,motto,event_type,program_ranking_enabled,program_hide_future_weeks)
 values(btrim(p_name),c.description,p_start,p_end,c.access_mode,c.listed,c.outsider_preview,c.registration_open,c.emblem,c.visual_theme,c.visual_style,c.motto,'program',c.program_ranking_enabled,c.program_hide_future_weeks) returning id into new_id;
 if c.access_mode='private' then insert into public.event_invitation_codes(challenge_id) values(new_id);end if;
 insert into public.program_sessions(challenge_id,session_date,starts_at,title,sport,unit,target,description,intensity,video_url,is_rest,cancelled)
 select new_id,p_start+(s.session_date-c.starts_on),s.starts_at,s.title,s.sport,s.unit,s.target,s.description,s.intensity,s.video_url,s.is_rest,s.cancelled
 from public.program_sessions s where s.challenge_id=p_challenge and p_start+(s.session_date-c.starts_on)<=p_end;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'duplicate_program',new_id::text,jsonb_build_object('challenge_id',p_challenge,'new_challenge_id',new_id));
 return new_id;
end$$;


create or replace function public.release_schema_version() returns integer
language sql stable security invoker set search_path='' as $$ select 86 $$;
notify pgrst,'reload schema';
commit;

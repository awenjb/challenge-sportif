-- 029: declarations of teammates are independent from bonus eligibility.
begin;

create or replace function public.validate_group_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare team uuid; n integer; additions uuid[];
begin
 if tg_op='UPDATE' then
  if new.group_member_ids=old.group_member_ids and new.user_id=old.user_id and new.challenge_id=old.challenge_id then return new;end if;
 end if;
 if cardinality(new.group_member_ids)=0 then return new;end if;
 if cardinality(new.group_member_ids)>50 or new.user_id=any(new.group_member_ids)
    or array_position(new.group_member_ids,null) is not null
    or (select count(distinct x) from unnest(new.group_member_ids) x)<>cardinality(new.group_member_ids)
 then raise exception 'Activité de groupe : sélection invalide';end if;

 additions:=new.group_member_ids;
 -- Retain previously valid teammates when editing historical activities after transfers.
 if tg_op='UPDATE' then
  if new.user_id=old.user_id and new.challenge_id=old.challenge_id then
   select coalesce(array_agg(x),'{}'::uuid[]) into additions
   from unnest(new.group_member_ids) x where not (x=any(old.group_member_ids));
  end if;
 end if;
 if cardinality(additions)=0 then return new;end if;

 select m.team_id into team from public.memberships m
 where m.challenge_id=new.challenge_id and m.user_id=new.user_id;
 if team is null then raise exception 'Activité de groupe : équipe requise';end if;
 select count(*) into n from public.memberships m join public.profiles p on p.id=m.user_id
 where m.challenge_id=new.challenge_id and m.team_id=team and not p.suspended and m.user_id=any(additions);
 if n<>cardinality(additions) then raise exception 'Sélectionne uniquement des coéquipiers actifs distincts';end if;
 return new;
end$$;

-- A declaration alone no longer locks bonus configuration. Existing eligible
-- activities still lock the amount/minimum, as before; frequency is unchanged.
create or replace function public.admin_set_group_bonus(p_challenge uuid,p_points numeric,p_min_members integer)
returns void language plpgsql security definer set search_path='' as $$
declare c public.challenges%rowtype;
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if p_points is null or p_min_members is null then raise exception 'Paramètres manquants';end if;
 select * into c from public.challenges where id=p_challenge and not archived and status in ('draft','published') for update;
 if not found then raise exception 'Édition clôturée ou introuvable';end if;
 if (p_points is distinct from c.group_bonus_points or p_min_members is distinct from c.group_bonus_min_members)
    and c.group_bonus_points>0 and exists(select 1 from public.activities a where a.challenge_id=p_challenge and cardinality(a.group_member_ids)>=c.group_bonus_min_members)
 then raise exception 'Bonus verrouillé : des activités admissibles au bonus existent déjà';end if;
 update public.challenges set group_bonus_points=p_points,group_bonus_min_members=p_min_members where id=p_challenge;
 insert into public.admin_audit(actor,action,target,detail) values(auth.uid(),'set_group_bonus',p_challenge::text,jsonb_build_object('points',p_points,'min_members',p_min_members));
end$$;

notify pgrst,'reload schema';
commit;

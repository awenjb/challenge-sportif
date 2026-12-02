-- 036: account rights and public privacy configuration.
begin;
create table public.privacy_settings (
 id integer primary key default 1 check(id=1),
 organization text not null default '' check(length(organization)<=200),
 contact_title text not null default '' check(length(contact_title)<=150),
 contact_email text not null default '' check(length(contact_email)<=254),
 hosting_region text not null default '' check(length(hosting_region)<=300),
 retention_policy text not null default '' check(length(retention_policy)<=4000),
 updated_at timestamptz not null default now()
);
insert into public.privacy_settings(id) values(1);
alter table public.privacy_settings enable row level security;
revoke all on public.privacy_settings from public,anon,authenticated;
create table public.account_deletion_requests (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 requested_at timestamptz not null default now()
);
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from public,anon,authenticated;

create function public.get_privacy_settings() returns jsonb language sql stable security definer set search_path='' as $$
 select to_jsonb(p)-'id' from public.privacy_settings p where p.id=1
$$;
create function public.admin_save_privacy_settings(p_organization text,p_contact_title text,p_contact_email text,p_hosting_region text,p_retention_policy text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 if btrim(coalesce(p_organization,''))='' or btrim(coalesce(p_contact_title,''))='' or btrim(coalesce(p_contact_email,'')) !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or btrim(coalesce(p_hosting_region,''))='' or btrim(coalesce(p_retention_policy,''))='' then raise exception 'Tous les renseignements de confidentialité doivent être complétés';end if;
 update public.privacy_settings set organization=btrim(p_organization),contact_title=btrim(p_contact_title),contact_email=btrim(p_contact_email),hosting_region=btrim(p_hosting_region),retention_policy=btrim(p_retention_policy),updated_at=now() where id=1;
 insert into public.admin_audit(actor,action,target) values(auth.uid(),'save_privacy_settings','1');
end$$;

-- Self-service exports work even for suspended accounts; no password hashes,
-- refresh tokens, secret QR codes, invitation codes or other users' emails.
create function public.export_my_data() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'format_version',1,'exported_at',now(),
 'account',jsonb_build_object('id',p.id,'display_name',p.display_name,'email',u.email,'created_at',u.created_at,'last_sign_in_at',u.last_sign_in_at,'suspended',p.suspended),
 'memberships',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',m.challenge_id,'challenge',c.name,'team',t.name) order by c.starts_on,c.id),'[]'::jsonb) from public.memberships m join public.challenges c on c.id=m.challenge_id left join public.teams t on t.id=m.team_id where m.user_id=p.id),
 'activities',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'challenge_id',a.challenge_id,'date',a.activity_date,'sport',r.label,'unit',r.unit,'quantity',a.quantity,'declared_teammates',a.group_member_ids) order by a.activity_date,a.id),'[]'::jsonb) from public.activities a join public.rules r on r.id=a.rule_id where a.user_id=p.id),
 'qr_bonus_claims',(select coalesce(jsonb_agg(jsonb_build_object('challenge_id',b.challenge_id,'date',b.activity_date,'title',e.title,'points',b.points,'claimed_at',b.claimed_at) order by b.activity_date,b.id),'[]'::jsonb) from public.bonus_claims b join public.bonus_events e on e.id=b.event_id where b.user_id=p.id),
 'computed_bonuses',(select coalesce(jsonb_agg(to_jsonb(x) order by x.activity_date,x.challenge_id,x.title),'[]'::jsonb) from (select m.challenge_id,b.activity_date,'Bonus de groupe'::text title,b.points from public.memberships m cross join lateral public.scoped_group_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id union all select m.challenge_id,b.activity_date,b.title,b.points from public.memberships m cross join lateral public.scoped_automatic_bonus_days(m.challenge_id,p.id,null)b where m.user_id=p.id)x),
 'deletion_requested_at',(select d.requested_at from public.account_deletion_requests d where d.user_id=p.id)
 ) from public.profiles p join auth.users u on u.id=p.id where p.id=auth.uid()
$$;

create function public.my_deletion_request() returns timestamptz language sql stable security definer set search_path='' as $$
 select requested_at from public.account_deletion_requests where user_id=auth.uid()
$$;
create function public.request_my_account_deletion(p_confirmation text) returns timestamptz language plpgsql security definer set search_path='' as $$
declare requested timestamptz;
begin
 if auth.uid() is null or not exists(select 1 from public.profiles where id=auth.uid()) then raise exception 'Accès refusé';end if;
 if p_confirmation is distinct from 'SUPPRIMER' then raise exception 'Confirmation requise';end if;
 insert into public.account_deletion_requests(user_id) values(auth.uid()) on conflict(user_id) do nothing;
 select requested_at into requested from public.account_deletion_requests where user_id=auth.uid();
 return requested;
end$$;
create function public.cancel_my_account_deletion() returns void language sql security definer set search_path='' as $$
 delete from public.account_deletion_requests where user_id=auth.uid()
$$;
create function public.admin_deletion_requests() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Accès refusé';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',d.user_id,'name',p.display_name,'email',u.email,'requested_at',d.requested_at,'is_admin',exists(select 1 from public.admins a where a.user_id=d.user_id)) order by d.requested_at,d.user_id),'[]'::jsonb) from public.account_deletion_requests d join public.profiles p on p.id=d.user_id join auth.users u on u.id=d.user_id);
end$$;

-- Use Supabase Auth dashboard/API for actual account removal. The profile
-- cascade cleans remaining group declarations and redacts matching audit records.
-- The trigger runs in the same transaction as deletion of the profile.
create function public.cleanup_deleted_profile() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update public.activities set group_member_ids=array_remove(group_member_ids,old.id)
 where old.id=any(group_member_ids) and user_id<>old.id;
 update public.admin_audit set actor=case when actor=old.id then '00000000-0000-0000-0000-000000000000'::uuid else actor end,
 target=case when target=old.id::text then null else target end,detail='{}'::jsonb
 where actor=old.id or target=old.id::text or detail::text like '%'||old.id::text||'%';
 return old;
end$$;
create trigger cleanup_deleted_profile before delete on public.profiles for each row execute function public.cleanup_deleted_profile();

revoke execute on function public.get_privacy_settings(),public.admin_save_privacy_settings(text,text,text,text,text),
 public.export_my_data(),public.my_deletion_request(),public.request_my_account_deletion(text),public.cancel_my_account_deletion(),public.admin_deletion_requests(),public.cleanup_deleted_profile() from public,anon,authenticated;
grant execute on function public.get_privacy_settings() to anon,authenticated;
grant execute on function public.admin_save_privacy_settings(text,text,text,text,text),public.export_my_data(),public.my_deletion_request(),public.request_my_account_deletion(text),public.cancel_my_account_deletion(),public.admin_deletion_requests() to authenticated;
notify pgrst,'reload schema';
commit;

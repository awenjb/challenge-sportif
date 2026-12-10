-- Regulation visibility and editing across participants, guests and organizers.
begin;
insert into public.challenges(id,name,starts_on,ends_on,status,access_mode,listed,outsider_preview) values
 ('10000000-0000-0000-0000-000000000983','Public CI',current_date-1,current_date+10,'published','public',true,true),
 ('10000000-0000-0000-0000-000000000984','Privé CI',current_date-1,current_date+10,'published','private',true,false),
 ('10000000-0000-0000-0000-000000000985','Non répertorié CI',current_date-1,current_date+10,'published','public',false,true),
 ('10000000-0000-0000-0000-000000000986','Sans aperçu CI',current_date-1,current_date+10,'published','public',true,false),
 ('10000000-0000-0000-0000-000000000987','Brouillon CI',current_date-1,current_date+10,'draft','public',true,true),
 ('10000000-0000-0000-0000-000000000988','Sans règlement CI',current_date-1,current_date+10,'published','public',true,true);
insert into public.event_invitation_codes(challenge_id,code) values('10000000-0000-0000-0000-000000000984','abcdef0123456789abcdef0123456789');
insert into public.memberships(challenge_id,user_id) values('10000000-0000-0000-0000-000000000984','00000000-0000-0000-0000-000000000002');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 if public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983',E'Participation\nFair-play') is distinct from E'Participation\nFair-play' then raise exception 'Regulation was not saved';end if;
 perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000984','Texte privé');
 perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000985','Texte non répertorié');
 perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000986','Texte sans aperçu');
 perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000987','Texte brouillon');
 if public.get_event_regulation('10000000-0000-0000-0000-000000000987') is distinct from 'Texte brouillon' then raise exception 'Draft editor read failed';end if;
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983',repeat('a',12001));raise exception 'Too long accepted' using errcode='P0002';exception when raise_exception then null;end;
end$$;
select public.admin_set_event_moderator('10000000-0000-0000-0000-000000000983','00000000-0000-0000-0000-000000000003',true,false,false,false,false);

-- A participant can read their event, but not write it or read unrelated drafts.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',true);
do $$begin
 if public.get_event_regulation('10000000-0000-0000-0000-000000000984') is distinct from 'Texte privé' then raise exception 'Private member cannot read';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000987') is not null then raise exception 'Draft exposed';end if;
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000984','Unauthorized');raise exception 'Participant changed regulation' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform * from public.event_regulations;raise exception 'Storage accessible directly' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;

-- A moderator edits only the assigned event. A private invitation provides a
-- scoped read, never access to other private/unlisted events.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.get_event_regulation('10000000-0000-0000-0000-000000000984') is not null or public.get_event_regulation('10000000-0000-0000-0000-000000000984','wrong') is not null then raise exception 'Uninvited private regulation exposed';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000984','abcdef0123456789abcdef0123456789') is distinct from 'Texte privé' then raise exception 'Invitation preview failed';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000985','anything') is not null or public.get_event_regulation('10000000-0000-0000-0000-000000000986','anything') is not null then raise exception 'Public hidden preview bypassed';end if;
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000984','Unauthorized');raise exception 'Moderator modified other event' using errcode='P0002';exception when insufficient_privilege then null;end;
 if public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983','Règlement actualisé') is distinct from 'Règlement actualisé' then raise exception 'Moderator cannot edit assigned event';end if;
end$$;

-- Anonymous users see only regulations of listed public events with previews.
reset role;
select set_config('request.jwt.claim.sub','',true);
set local role anon;
do $$begin
 if public.get_event_regulation('10000000-0000-0000-0000-000000000983') is distinct from 'Règlement actualisé' then raise exception 'Public regulation unreadable';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000988') is distinct from '' then raise exception 'Empty regulation contract failed';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000984','abcdef0123456789abcdef0123456789') is not null or public.get_event_regulation('10000000-0000-0000-0000-000000000985') is not null or public.get_event_regulation('10000000-0000-0000-0000-000000000986') is not null or public.get_event_regulation('10000000-0000-0000-0000-000000000987') is not null then raise exception 'Guest data leak';end if;
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983','Unauthorized');raise exception 'Anonymous write allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
 begin perform * from public.event_regulations;raise exception 'Anonymous storage read' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
reset role;
update public.profiles set suspended=true where id='00000000-0000-0000-0000-000000000003';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000003',true);
do $$begin
 if public.get_event_regulation('10000000-0000-0000-0000-000000000983') is not null then raise exception 'Suspended moderator read allowed';end if;
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983','Unauthorized');raise exception 'Suspended moderator write allowed' using errcode='P0002';exception when insufficient_privilege then null;end;
end$$;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
do $$begin
 if public.admin_save_event_regulation('10000000-0000-0000-0000-000000000983',E' \n ') is distinct from '' then raise exception 'Clear regulation failed';end if;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000983') is distinct from '' then raise exception 'Cleared regulation still available';end if;
end$$;
reset role;
update public.challenges set status='closed' where id='10000000-0000-0000-0000-000000000984';
set local role authenticated;
do $$begin
 begin perform public.admin_save_event_regulation('10000000-0000-0000-0000-000000000984','Unauthorized');raise exception 'Closed event modified' using errcode='P0002';exception when raise_exception then null;end;
 if public.get_event_regulation('10000000-0000-0000-0000-000000000984') is distinct from 'Texte privé' then raise exception 'Closed regulation missing';end if;
end$$;
reset role;
rollback;

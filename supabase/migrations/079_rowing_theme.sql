begin;
alter table public.challenges drop constraint if exists challenges_visual_theme_check;
alter table public.challenges add constraint challenges_visual_theme_check check(visual_theme in ('original','halloween','christmas','forest','ocean','volcano','aurora','eclipse','boreal','signature','rowing'));
create or replace function public.release_schema_version() returns integer language sql stable security invoker set search_path='' as $$ select 79 $$;
notify pgrst,'reload schema';
commit;

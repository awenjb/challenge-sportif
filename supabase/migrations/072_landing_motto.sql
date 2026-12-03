-- 072: update the previous landing motto without overwriting unrelated custom titles.
begin;
update public.site_home set title='Toutes les activités comptent.'
where id=1 and lower(rtrim(btrim(title),'.! ')) in ('à chaque activité, un pas de plus','chaque effort compte','bouger ensemble, aller plus loin');
commit;

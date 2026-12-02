-- 052: additional medal symbols, preserving existing colors and icons.
begin;
alter table public.event_successes drop constraint if exists event_successes_icon_check;
alter table public.event_successes add constraint event_successes_icon_check check(
 icon in ('trophy','star','team','activity','bolt','check') or (
 split_part(icon,':',1) in ('trophy','star','team','activity','bolt','check','medal','flame','target','heart','crown','flag','shield','diamond','clock','calendar','sun','mountain','compass','sparkles','gift','laurel','rocket','finish','droplet','flame-double','waves','snowflake','sunrise','moon','hourglass','infinity','footprints','trend-up','handshake','battery','sport-bike','sport-run','sport-swim','sport-walk','sport-hike','sport-row','sport-strength','sport-plank','sport-squat','sport-stretch','sport-climb','sport-yoga','sport-circuit','sport-skate','sport-ski','sport-pushup','sport-lunge','sport-burpee','sport-light','sport-moderate','sport-high')
 and split_part(icon,':',2) in ('neutral','bronze','silver','gold','sapphire','ruby','emerald','amethyst','rose-quartz')
 and icon=split_part(icon,':',1)||':'||split_part(icon,':',2)
 ));
notify pgrst,'reload schema';
commit;

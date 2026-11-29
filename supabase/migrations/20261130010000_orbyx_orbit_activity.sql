-- Return public activity totals without exposing profiles or private music pods.
create function public.orbyx_orbit_activity(p_state text, p_city text)
returns table (active_people bigint, active_music_pods bigint)
language sql stable security definer set search_path = ''
as $$
  select (
    select count(distinct m.user_id)
    from public.cities c
    join public.hotspots h on h.city_id = c.id and h.is_city_chat
    join public.hotspot_members m on m.hotspot_id = h.id
    where c.is_active and c.state = p_state and c.name = p_city
      and m.status = 'active' and m.expires_at > now()
      and m.last_seen_at > now() - interval '90 seconds'
  ), (
    select count(*) from public.music_rooms r
    where r.mode = 'free' and r.status = 'active' and r.expires_at > now()
  );
$$;
revoke all on function public.orbyx_orbit_activity(text, text) from public;
grant execute on function public.orbyx_orbit_activity(text, text) to anon, authenticated;

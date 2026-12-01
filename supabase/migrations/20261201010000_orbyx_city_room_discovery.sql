create function public.orbyx_city_room_discovery()
returns table (id uuid, name text, city_id uuid, city_name text, state text,
  active_people bigint, game_running boolean)
language sql stable security definer set search_path = ''
as $$
  select h.id, h.name, c.id, c.name, c.state,
    (select count(distinct m.user_id)
      from public.hotspot_members m
      where m.hotspot_id = h.id and m.status = 'active'
        and m.expires_at > now() and m.last_seen_at > now() - interval '90 seconds'),
    exists (select 1 from public.room_game_sessions g
      where g.room_id = h.id::text and g.status = 'active' and g.expires_at > now())
  from public.hotspots h
  join public.cities c on c.id = h.city_id
  where auth.uid() is not null and c.is_active and h.is_city_chat
    and h.status = 'approved'
  order by c.name, h.name, h.id;
$$;

revoke all on function public.orbyx_city_room_discovery() from public, anon;
grant execute on function public.orbyx_city_room_discovery() to authenticated;

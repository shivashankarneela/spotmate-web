-- Keep room calls independent of the existing direct-call tables.
create table public.room_group_calls (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.hotspots(id) on delete cascade,
  started_by uuid references auth.users(id) on delete set null,
  is_video boolean not null,
  started_at timestamptz not null default now(),
  ended_at timestamptz
);

create unique index room_group_calls_one_active
on public.room_group_calls (room_id) where ended_at is null;

create table public.room_group_call_participants (
  call_id uuid not null references public.room_group_calls(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  left_at timestamptz,
  primary key (call_id, user_id)
);

alter table public.room_group_calls enable row level security;
alter table public.room_group_call_participants enable row level security;

revoke all on public.room_group_calls, public.room_group_call_participants
from public, anon, authenticated;
grant select on public.room_group_calls, public.room_group_call_participants
to authenticated;

create policy "Room members can read group calls"
on public.room_group_calls for select to authenticated
using (exists (
  select 1 from public.hotspot_members m
  where m.hotspot_id = room_group_calls.room_id
    and m.user_id = (select auth.uid()) and m.status = 'active'
    and m.expires_at > now()
));

create policy "Room members can read group call participants"
on public.room_group_call_participants for select to authenticated
using (exists (
  select 1 from public.room_group_calls c
  where c.id = room_group_call_participants.call_id
));

-- Clients must identify the observed call when joining. A stale Join action
-- never starts a replacement or silently joins a different session.
create function public.enter_room_group_call(
  p_room_id uuid,
  p_is_video boolean,
  p_expected_call_id uuid default null
)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  active_call uuid;
begin
  if actor is null or not exists (
    select 1 from public.hotspot_members m where m.hotspot_id = p_room_id
      and m.user_id = actor and m.status = 'active' and m.expires_at > now()
  ) then
    raise exception 'Active room membership is required' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('room-group-call:' || p_room_id::text, 0));
  select id into active_call from public.room_group_calls
    where room_id = p_room_id and ended_at is null;

  update public.room_group_call_participants
    set left_at = now()
    where call_id = active_call and left_at is null
      and last_seen_at <= now() - interval '90 seconds';

  if active_call is not null and not exists (
    select 1 from public.room_group_call_participants
    where call_id = active_call and left_at is null
  ) then
    update public.room_group_calls set ended_at = now() where id = active_call;
    active_call := null;
  end if;

  if p_expected_call_id is not null
      and active_call is distinct from p_expected_call_id then
    return null;
  end if;

  if active_call is null then
    insert into public.room_group_calls (room_id, started_by, is_video)
      values (p_room_id, actor, p_is_video) returning id into active_call;
  end if;

  if not exists (
    select 1 from public.room_group_call_participants
    where call_id = active_call and user_id = actor and left_at is null
  ) and (
    select count(*) from public.room_group_call_participants
    where call_id = active_call and left_at is null
  ) >= 4 then
    raise exception 'Group call is full';
  end if;

  insert into public.room_group_call_participants (call_id, user_id)
    values (active_call, actor)
    on conflict (call_id, user_id) do update set
      joined_at = case when room_group_call_participants.left_at is null
        then room_group_call_participants.joined_at else now() end,
      last_seen_at = now(), left_at = null;
  return active_call;
end;
$$;

create function public.leave_room_group_call(p_call_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  target_room uuid;
begin
  select c.room_id into target_room from public.room_group_calls c
  join public.room_group_call_participants p on p.call_id = c.id
  where c.id = p_call_id and p.user_id = auth.uid() and c.ended_at is null;
  if target_room is null then return; end if;
  perform pg_advisory_xact_lock(hashtextextended('room-group-call:' || target_room::text, 0));
  update public.room_group_call_participants set left_at = now()
    where call_id = p_call_id and user_id = auth.uid() and left_at is null;
  if not exists (
    select 1 from public.room_group_call_participants
      where call_id = p_call_id and left_at is null
        and last_seen_at > now() - interval '90 seconds'
  ) then
    update public.room_group_calls set ended_at = now()
      where id = p_call_id and ended_at is null;
  end if;
end;
$$;

revoke all on function public.enter_room_group_call(uuid, boolean, uuid),
  public.leave_room_group_call(uuid) from public, anon, authenticated;
grant execute on function public.enter_room_group_call(uuid, boolean, uuid),
  public.leave_room_group_call(uuid) to authenticated;

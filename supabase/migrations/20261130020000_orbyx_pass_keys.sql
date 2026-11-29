create schema if not exists private;
create table private.orbyx_keys (
  user_id uuid primary key references auth.users on delete cascade,
  pin text not null unique check (pin ~ '^[0-9]{6}$')
);
create table private.orbyx_devices (
  digest text primary key,
  user_id uuid not null references private.orbyx_keys on delete cascade,
  failures smallint not null default 0,
  expires_at timestamptz not null default now() + interval '90 days'
);
alter table private.orbyx_keys enable row level security;
alter table private.orbyx_devices enable row level security;
revoke all on private.orbyx_keys, private.orbyx_devices from public, anon, authenticated;
create function private.allocate_orbyx_key(uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare bytes bytea; n integer;
begin
  for attempt in 1..128 loop
    if exists (select 1 from private.orbyx_keys where user_id=uid) then return; end if;
    bytes := extensions.gen_random_bytes(3);
    n := get_byte(bytes,0)*65536 + get_byte(bytes,1)*256 + get_byte(bytes,2);
    if n >= 16000000 then continue; end if;
    insert into private.orbyx_keys values(uid,lpad((n % 1000000)::text,6,'0'))
      on conflict do nothing;
    if found then return; end if;
  end loop;
  raise exception 'Unable to allocate account key';
end $$;
create function private.allocate_new_orbyx_key() returns trigger
language plpgsql security definer set search_path = '' as $$
begin perform private.allocate_orbyx_key(new.id); return new; end $$;
create trigger allocate_orbyx_key after insert on auth.users
for each row execute function private.allocate_new_orbyx_key();
do $$ declare uid uuid; begin
  for uid in select id from auth.users loop perform private.allocate_orbyx_key(uid); end loop;
end $$;
create function public.my_orbyx_key() returns text language sql security definer
set search_path = '' as $$ select pin from private.orbyx_keys where user_id=auth.uid() $$;
create function public.trust_orbyx_device(device_digest text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if device_digest !~ '^[0-9a-f]{64}$' or auth.uid() is null then raise exception 'Invalid enrollment'; end if;
  insert into private.orbyx_devices(digest,user_id) values(device_digest,auth.uid());
end $$;
create function public.verify_orbyx_device(device_digest text, entered_key text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare owner_id uuid;
begin
  select user_id into owner_id from private.orbyx_devices where digest=device_digest
    and failures<3 and expires_at>now() for update;
  if owner_id is null then return null; end if;
  if exists(select 1 from private.orbyx_keys where user_id=owner_id and pin=entered_key) then
    update private.orbyx_devices set failures=0 where digest=device_digest;
    return owner_id;
  end if;
  update private.orbyx_devices set failures=failures+1 where digest=device_digest;
  return null;
end $$;
create function public.orbyx_recovery_email(handle text) returns text language sql security definer
set search_path = '' as $$
  select u.email from auth.users u join public.user_profiles p on p.id=u.id
  left join private.spotmate_ids i on i.user_id=u.id
  where lower(i.spotmate_id)=lower(handle) or lower(p.username)=lower(handle)
  order by (lower(i.spotmate_id)=lower(handle)) desc nulls last, u.id limit 1
$$;
revoke all on function private.allocate_orbyx_key(uuid),private.allocate_new_orbyx_key(),
  public.my_orbyx_key(),public.trust_orbyx_device(text),public.verify_orbyx_device(text,text),
  public.orbyx_recovery_email(text) from public,anon,authenticated;
grant execute on function public.my_orbyx_key(), public.trust_orbyx_device(text) to authenticated;
grant execute on function public.verify_orbyx_device(text,text),public.orbyx_recovery_email(text) to service_role;

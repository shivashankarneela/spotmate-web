-- Orbyx six-digit device PASS KEY reset. A trusted backend verifies the
-- user's current account password before invoking this service_role-only RPC.
-- User-selected keys are device-bound; they need not be globally unique.
alter table private.orbyx_keys
  drop constraint if exists orbyx_keys_pin_key;

create or replace function public.reset_orbyx_pass_key_for_user(
  p_user_id uuid, p_new_key text, p_device_digest text
) returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  if p_user_id is null
     or p_new_key is null or p_new_key !~ '^[0-9]{6}$'
     or p_device_digest is null or p_device_digest !~ '^[0-9a-f]{64}$'
  then
    raise exception 'Invalid PASS KEY reset request';
  end if;

  update private.orbyx_keys
     set pin = p_new_key
   where user_id = p_user_id and pin is distinct from p_new_key;
  if not found then
    raise exception 'New PASS KEY must differ from the previous key';
  end if;

  -- Revoke all previous device links, including those locked after 3 failures.
  delete from private.orbyx_devices where user_id = p_user_id;
  insert into private.orbyx_devices (digest, user_id, failures, expires_at)
  values (p_device_digest, p_user_id, 0, now() + interval '90 days');
end
$$;

revoke all on function public.reset_orbyx_pass_key_for_user(uuid,text,text)
  from public, anon, authenticated;
grant execute on function public.reset_orbyx_pass_key_for_user(uuid,text,text)
  to service_role;

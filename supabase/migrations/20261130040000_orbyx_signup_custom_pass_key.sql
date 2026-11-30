-- New Orbyx accounts choose a six-digit device-linked PASS KEY at signup.
-- Existing keys and existing users remain untouched.
-- The temporary signup key is consumed inside the auth.users INSERT
-- transaction and is removed from public user_metadata immediately.
alter table private.orbyx_keys
  drop constraint if exists orbyx_keys_pin_key;

create or replace function private.allocate_new_orbyx_key()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  selected_key text;
begin
  selected_key := new.raw_user_meta_data ->> 'orbyx_signup_pass_key';
  if selected_key is not null and selected_key ~ '^[0-9]{6}$' then
    insert into private.orbyx_keys(user_id,pin)
    values (new.id, selected_key)
    on conflict (user_id) do nothing;
  else
    -- Preserve existing signup/legacy flows that do not specify a PASS KEY.
    perform private.allocate_orbyx_key(new.id);
  end if;

  -- Do not retain the six-digit credential in user-editable auth metadata.
  if new.raw_user_meta_data ? 'orbyx_signup_pass_key' then
    update auth.users
      set raw_user_meta_data =
        coalesce(raw_user_meta_data, '{}'::jsonb) - 'orbyx_signup_pass_key'
      where id = new.id;
  end if;
  return new;
end
$$;

revoke all on function private.allocate_new_orbyx_key()
  from public, anon, authenticated;

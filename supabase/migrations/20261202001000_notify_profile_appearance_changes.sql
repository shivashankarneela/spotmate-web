-- The computed profile_look changes with inventory. Signal existing profile
-- subscriptions after an equipped appearance changes.
create function private.notify_profile_appearance_change()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if (old.equipped is distinct from new.equipped
      or old.show_on_profile is distinct from new.show_on_profile
      or old.expires_at is distinct from new.expires_at)
    and (old.show_on_profile or new.show_on_profile)
    and exists (
      select 1 from public.store_items
      where id = new.item_id and category in ('Avatars', 'Costumes')
    )
  then
    update public.user_profiles set updated_at = now() where id = new.user_id;
  end if;
  return new;
end;
$$;

revoke all on function private.notify_profile_appearance_change() from public, anon, authenticated;
create trigger notify_profile_appearance_change
after update of equipped, show_on_profile, expires_at on public.store_inventory
for each row execute function private.notify_profile_appearance_change();

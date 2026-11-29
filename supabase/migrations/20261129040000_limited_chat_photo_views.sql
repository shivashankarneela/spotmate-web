-- Limited-view media lives outside the normal chat media buckets.
insert into storage.buckets (id, name, public)
values ('limited-chat-photos', 'limited-chat-photos', false);

create table public.limited_chat_photos (
  id uuid primary key default gen_random_uuid(),
  direct_message_id uuid unique references public.messages(id) on delete cascade,
  room_message_id uuid unique references public.hotspot_messages(id) on delete cascade,
  object_path text not null unique,
  view_limit smallint not null check (view_limit in (1, 2)),
  check (num_nonnulls(direct_message_id, room_message_id) = 1)
);

create table public.limited_chat_photo_views (
  photo_id uuid not null references public.limited_chat_photos(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  views_used smallint not null check (views_used between 1 and 2),
  primary key (photo_id, recipient_id)
);

alter table public.limited_chat_photos enable row level security;
alter table public.limited_chat_photo_views enable row level security;
revoke all on public.limited_chat_photos, public.limited_chat_photo_views
from public, anon, authenticated;
grant select, insert, update, delete on public.limited_chat_photos,
  public.limited_chat_photo_views to service_role;

-- The trusted media endpoint must validate the caller's JWT and use its
-- subject for p_recipient_id. Paths are returned only to the service role.
create function public.claim_limited_chat_photo(
  p_photo_id uuid, p_recipient_id uuid
)
returns table (object_path text, remaining_views integer)
language plpgsql
set search_path = ''
as $$
declare
  photo public.limited_chat_photos%rowtype;
  used integer;
begin
  select * into photo from public.limited_chat_photos p where p.id = p_photo_id;
  if not found or p_recipient_id is null then return; end if;

  if photo.direct_message_id is not null then
    if not exists (
      select 1 from public.messages m
      join public.conversation_members cm on cm.conversation_id = m.conversation_id
      where m.id = photo.direct_message_id and cm.user_id = p_recipient_id
        and m.sender_id <> p_recipient_id
    ) then return; end if;
  elsif not exists (
    select 1 from public.hotspot_messages m
    join public.hotspot_members hm on hm.hotspot_id = m.hotspot_id
    where m.id = photo.room_message_id and hm.user_id = p_recipient_id
      and hm.status = 'active' and hm.expires_at > now()
      and m.sender_id <> p_recipient_id and m.deleted_at is null
  ) then return;
  end if;

  insert into public.limited_chat_photo_views as counter
    (photo_id, recipient_id, views_used)
  values (photo.id, p_recipient_id, 1)
  on conflict (photo_id, recipient_id) do update
    set views_used = counter.views_used + 1
    where counter.views_used < photo.view_limit
  returning counter.views_used into used;

  if used is not null then
    return query select photo.object_path, photo.view_limit::integer - used;
  end if;
end;
$$;

revoke all on function public.claim_limited_chat_photo(uuid, uuid)
from public, anon, authenticated;
grant execute on function public.claim_limited_chat_photo(uuid, uuid)
to service_role;

create table public.pending_limited_chat_photos (
  id uuid primary key,
  sender_id uuid not null references auth.users(id) on delete cascade,
  view_limit smallint not null check (view_limit in (1, 2))
);

alter table public.pending_limited_chat_photos enable row level security;
revoke all on public.pending_limited_chat_photos from public, anon, authenticated;
grant select, insert, delete on public.pending_limited_chat_photos to service_role;

-- Attach a staged photo in the same transaction as the normal, RLS-checked send.
create function public.attach_limited_chat_photo()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  marker text;
  photo_id uuid;
  photo_limit smallint;
begin
  marker := case when TG_TABLE_NAME = 'messages' then to_jsonb(new)->>'message'
                 else to_jsonb(new)->>'body' end;
  if marker is null or marker !~ '^\[hb-photo:[0-9a-f-]{36}:[12]\]$' then
    return new;
  end if;
  photo_id := split_part(marker, ':', 2)::uuid;
  delete from public.pending_limited_chat_photos
    where id = photo_id and sender_id = new.sender_id
      and view_limit = substring(split_part(marker, ':', 3), 1, 1)::smallint
    returning view_limit into photo_limit;
  if not found then raise exception 'Photo upload could not be verified'; end if;

  insert into public.limited_chat_photos
    (id, direct_message_id, room_message_id, object_path, view_limit)
  values (photo_id, case when TG_TABLE_NAME = 'messages' then new.id end,
    case when TG_TABLE_NAME = 'hotspot_messages' then new.id end,
    photo_id::text, photo_limit);
  return new;
end;
$$;
revoke all on function public.attach_limited_chat_photo() from public, anon, authenticated;

create trigger attach_limited_chat_photo after insert on public.messages
for each row execute function public.attach_limited_chat_photo();
create trigger attach_limited_chat_photo after insert on public.hotspot_messages
for each row execute function public.attach_limited_chat_photo();

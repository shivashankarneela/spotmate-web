create index if not exists hotspot_messages_room_page_idx
  on public.hotspot_messages (hotspot_id, created_at desc, id desc);

create index if not exists messages_conversation_page_idx
  on public.messages (conversation_id, created_at desc, id desc);

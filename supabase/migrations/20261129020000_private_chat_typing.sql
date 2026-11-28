-- Authorize private typing broadcasts for conversation members only.
create policy "Conversation members receive typing broadcasts"
on realtime.messages for select to authenticated
using (
  extension = 'broadcast'
  and case when realtime.topic() ~ '^haloberry-dm-typing:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then private.is_conversation_member(split_part(realtime.topic(), ':', 2)::uuid)
      else false end
);

create policy "Conversation members send typing broadcasts"
on realtime.messages for insert to authenticated
with check (
  extension = 'broadcast'
  and case when realtime.topic() ~ '^haloberry-dm-typing:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then private.is_conversation_member(split_part(realtime.topic(), ':', 2)::uuid)
      else false end
);

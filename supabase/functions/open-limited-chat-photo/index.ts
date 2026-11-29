import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return new Response(null, { status: 405, headers });

  const token = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return new Response(null, { status: 401, headers });

  const url = Deno.env.get("SUPABASE_URL")!;
  const auth = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    auth: { persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: { user }, error: authError } = await auth.auth.getUser(token);
  if (authError || !user) return new Response(null, { status: 401, headers });

  const body = await request.json().catch(() => null);
  const id = body?.photoId;
  if (typeof id !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
    return new Response(null, { status: 400, headers });
  }

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const { data: candidate, error: photoError } = await admin
    .from("limited_chat_photos").select("object_path, direct_message_id, room_message_id").eq("id", id).maybeSingle();
  if (photoError) return new Response(null, { status: 500, headers });
  if (!candidate) return new Response(null, { status: 404, headers });
  const { data: visible, error: visibilityError } = await auth
    .from(candidate.direct_message_id ? "messages" : "hotspot_messages")
    .select("id").eq("id", candidate.direct_message_id ?? candidate.room_message_id)
    .neq("sender_id", user.id).maybeSingle();
  if (visibilityError) return new Response(null, { status: 500, headers });
  if (!visible) return new Response(null, { status: 404, headers });
  const { data: photo, error: mediaError } = await admin.storage
    .from("limited-chat-photos").download(candidate.object_path);
  if (mediaError || !photo) return new Response(null, { status: 503, headers });

  const { data: claim, error: claimError } = await admin.rpc("claim_limited_chat_photo", {
    p_photo_id: id,
    p_recipient_id: user.id,
  }).maybeSingle();
  if (claimError) return new Response(null, { status: 500, headers });
  if (!claim) return new Response(null, { status: 404, headers });

  return new Response(photo, {
    headers: {
      ...headers,
      "Content-Type": photo.type || "application/octet-stream",
      "X-Content-Type-Options": "nosniff",
      "X-Remaining-Views": String(claim.remaining_views),
      "Access-Control-Expose-Headers": "X-Remaining-Views",
    },
  });
});

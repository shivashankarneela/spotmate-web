import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const idPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (request.method !== "POST") return new Response(null, { status: 405, headers });
  const token = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return new Response(null, { status: 401, headers });

  const url = Deno.env.get("SUPABASE_URL")!;
  const client = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    auth: { persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: { user }, error: authError } = await client.auth.getUser(token);
  if (authError || !user) return new Response(null, { status: 401, headers });

  const form = await request.formData().catch(() => null);
  const file = form?.get("photo");
  const target = form?.get("target");
  const scope = form?.get("scope");
  const limit = form?.get("limit");
  const reply = form?.get("reply");
  if (!(file instanceof File) || file.size === 0 || file.size > 5 * 1024 * 1024 ||
      !["image/jpeg", "image/png", "image/webp"].includes(file.type) ||
      typeof target !== "string" || !idPattern.test(target) ||
      (scope !== "direct" && scope !== "room") || (limit !== "1" && limit !== "2") ||
      (reply != null && (typeof reply !== "string" || !idPattern.test(reply)))) {
    return new Response(null, { status: 400, headers });
  }

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const id = crypto.randomUUID();
  const bucket = admin.storage.from("limited-chat-photos");
  const { error: uploadError } = await bucket.upload(id, file);
  if (uploadError) return new Response(null, { status: 503, headers });

  const { error: stageError } = await admin.from("pending_limited_chat_photos")
    .insert({ id, sender_id: user.id, view_limit: Number(limit) });
  if (stageError) {
    await bucket.remove([id]);
    return new Response(null, { status: 503, headers });
  }

  const marker = `[hb-photo:${id}:${limit}]`;
  const shared = { sender_id: user.id, ...(reply ? { reply_to: reply } : {}) };
  const { error: sendError } = scope === "direct"
    ? await client.from("messages").insert({ ...shared, conversation_id: target, message: marker })
    : await client.from("hotspot_messages").insert({ ...shared, hotspot_id: target, body: marker });
  if (sendError) {
    // The staging row is consumed only when the message transaction commits.
    const { data: unused } = await admin.from("pending_limited_chat_photos")
      .delete().eq("id", id).select("id").maybeSingle();
    if (unused) await bucket.remove([id]);
    return new Response(null, { status: 503, headers });
  }
  return Response.json({ sent: true }, { headers });
});

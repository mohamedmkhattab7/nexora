// Deploy: npx supabase functions deploy purge-verification   (JWT verification ON, default)
// Deletes verification documents after an account is approved.
// 0011_verification_counters.sql clears the path on the profile and queues it in verification_cleanup;
// storage files can only be deleted through the Storage API, so this function does it.
// Who may call it: the owner (admin account) or the service role (a scheduled call).
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(url, serviceKey);

  const bearer = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (bearer !== serviceKey) {
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    });
    const { data: { user } } = await userClient.auth.getUser();
    if (!user) return json({ error: "unauthorized" }, 401);
    const { data: me } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
    if (me?.role !== "admin") return json({ error: "forbidden" }, 403);
  }

  let deleted = 0;
  for (let round = 0; round < 10; round++) {
    const { data: rows, error } = await admin.from("verification_cleanup").select("path").limit(100);
    if (error) return json({ error: error.message, deleted }, 500);
    if (!rows || rows.length === 0) break;
    const paths = rows.map((r: { path: string }) => r.path);
    const { error: rmErr } = await admin.storage.from("verification").remove(paths);
    if (rmErr) return json({ error: rmErr.message, deleted }, 500);   // keep the queue: the next call retries
    await admin.from("verification_cleanup").delete().in("path", paths);
    deleted += paths.length;
  }
  return json({ ok: true, deleted });
});

// Deploy: npx supabase functions deploy send-push --no-verify-jwt
// Set secret: npx supabase secrets set WEBHOOK_SECRET=<long-random-string>
// Triggered by a Database Webhook on public.notifications INSERT (see README).
import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  if (req.headers.get("x-webhook-secret") !== Deno.env.get("WEBHOOK_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }
  const { record } = await req.json();              // the new notifications row
  if (record.silent) return new Response(JSON.stringify({ sent: 0, reason: "silent" })); // bulk notices: in-app only
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const { data: prof } = await admin.from("profiles").select("push_enabled").eq("id", record.user_id).maybeSingle();
  if (!prof?.push_enabled) return new Response(JSON.stringify({ sent: 0, reason: "disabled" }));

  const { data: rows } = await admin.from("push_tokens").select("token").eq("user_id", record.user_id);
  const tokens = (rows ?? []).map((r) => r.token);
  if (!tokens.length) return new Response(JSON.stringify({ sent: 0 }));

  const res = await fetch("https://exp.host/--/api/v2/push/send", {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify(tokens.map((to) => ({ to, sound: "default", title: "NEXORA", body: record.text, data: { id: record.id } }))),
  });
  const tickets: any[] = (await res.json()).data ?? [];

  // remove tokens of uninstalled apps so we stop sending to them
  const dead = tickets
    .map((t, i) => (t.status === "error" && t.details?.error === "DeviceNotRegistered" ? tokens[i] : null))
    .filter(Boolean) as string[];
  if (dead.length) await admin.from("push_tokens").delete().in("token", dead);

  return new Response(JSON.stringify({ sent: tokens.length, removed: dead.length }));
});

// Deploy: npx supabase functions deploy export-data   (JWT verification ON)
// Returns everything NEXORA stores about the caller, as JSON (data portability).
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const url = Deno.env.get("SUPABASE_URL")!;
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: { user } } = await userClient.auth.getUser();
  if (!user) return json({ error: "unauthorized" }, 401);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const uid = user.id;
  const own = (table: string) => admin.from(table).select("*").eq("user_id", uid);
  const [profile, contact, exp, port, apps, notes, searches, saved] = await Promise.all([
    admin.from("profiles").select("*").eq("id", uid).maybeSingle(),
    admin.from("contacts").select("*").eq("user_id", uid).maybeSingle(),
    own("experiences"), own("portfolio_items"), own("applications"),
    own("notifications"), own("saved_searches"), own("saved_jobs"),
  ]);
  return json({
    exported_at: new Date().toISOString(),
    profile: profile.data, contact: contact.data,
    experiences: exp.data, portfolio: port.data, applications: apps.data,
    notifications: notes.data, saved_searches: searches.data, saved_jobs: saved.data,
  });
});

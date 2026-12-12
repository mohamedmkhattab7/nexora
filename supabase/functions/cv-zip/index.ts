// Deploy: npx supabase functions deploy cv-zip
// Builds a ZIP of applicant CVs. Every CV goes through check_cv_access (same rules as viewing one CV:
// verified company, package limit, logged view). The CV sent with each application is used.
import { createClient } from "npm:@supabase/supabase-js@2";
import JSZip from "npm:jszip@3.10.1";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const url = Deno.env.get("SUPABASE_URL")!;
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
  });
  const { data: { user } } = await userClient.auth.getUser();
  if (!user) return json({ error: "unauthorized" }, 401);

  const { jobId } = await req.json();
  const { data: job } = await userClient.from("jobs").select("id, title").eq("id", jobId).maybeSingle();
  if (!job) return json({ error: "forbidden" }, 403);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: apps } = await admin
    .from("applications")
    .select("id, cv_path, profiles!inner(name)")
    .eq("job_id", jobId)
    .neq("status", "Withdrawn");

  const zip = new JSZip();
  let added = 0, skipped = 0;
  for (const a of (apps ?? []) as any[]) {
    if (!a.cv_path) { skipped++; continue; }
    const { data: check } = await userClient.rpc("check_cv_access", { p_app: a.id });
    if (!check?.ok) { skipped++; continue; }
    const { data: blob, error } = await admin.storage.from("cvs").download(a.cv_path);
    if (error || !blob) { skipped++; continue; }
    zip.file(`${String(a.profiles.name).replace(/[\\/]/g, "_")}-${a.cv_path.split("/").pop()}`, await blob.arrayBuffer());
    added++;
  }
  if (!added) return json({ error: "No CVs could be exported. Check verification or your package limit." }, 403);
  const bytes = await zip.generateAsync({ type: "uint8array" });
  return json({ data: encodeBase64(bytes), name: `${job.title}-CVs.zip`, added, skipped });
});

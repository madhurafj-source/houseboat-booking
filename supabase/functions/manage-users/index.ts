// manage-users: lets the ADMIN create staff and agent logins and reset passwords.
// It runs on Supabase's servers because creating logins needs the secret key,
// which must never be placed in the website.
// Every call is checked: the caller must be signed in AND be an active admin.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

// The secret key: older projects call it the service_role key.
function secretKey(): string {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS") ?? "";
  try {
    const m = JSON.parse(raw);
    return m.default ?? (Object.values(m)[0] as string) ?? "";
  } catch {
    return raw;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "Use POST." });
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const key = secretKey();
    if (!url || !key) return json(500, { error: "The function is missing its Supabase keys." });
    const admin = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });

    // 1. Who is calling?
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (!token) return json(401, { error: "Please sign in." });
    const { data: who, error: whoErr } = await admin.auth.getUser(token);
    if (whoErr || !who?.user) return json(401, { error: "Please sign in again." });

    // 2. Are they an active admin?
    const { data: me } = await admin.from("profiles").select("role, active").eq("id", who.user.id).maybeSingle();
    if (!me || me.role !== "admin" || !me.active) return json(403, { error: "Only an admin can do this." });

    // 3. Do what was asked
    const body = await req.json().catch(() => ({}));
    const password = typeof body.password === "string" ? body.password : "";
    if (password.length < 8 || password.length > 72) {
      return json(400, { error: "The password must be 8 to 72 characters long." });
    }

    if (body.action === "create") {
      const email = String(body.email ?? "").trim().toLowerCase();
      const fullName = String(body.full_name ?? "").trim().slice(0, 80);
      const role = body.role;
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json(400, { error: "Enter a valid email address." });
      if (!fullName) return json(400, { error: "Enter the person's name." });
      if (role !== "staff" && role !== "agent") return json(400, { error: "Choose staff or agent." });

      const { data, error } = await admin.auth.admin.createUser({
        email, password, email_confirm: true, user_metadata: { full_name: fullName },
      });
      if (error || !data?.user) {
        const m = error?.message ?? "";
        if (/already|registered|exists/i.test(m)) return json(409, { error: "A login with this email already exists." });
        return json(400, { error: m || "Could not create the login." });
      }
      // The database adds a "pending" profile automatically. Give it the real role and name.
      const { error: pe } = await admin.from("profiles")
        .upsert({ id: data.user.id, email, full_name: fullName, role, active: true }, { onConflict: "id" });
      if (pe) return json(500, { error: "The login was created but its role could not be set: " + pe.message });
      return json(200, { ok: true, id: data.user.id, email, role });
    }

    if (body.action === "set_password") {
      const id = String(body.user_id ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(id)) return json(400, { error: "Unknown person." });
      const { error } = await admin.auth.admin.updateUserById(id, { password });
      if (error) return json(400, { error: error.message });
      return json(200, { ok: true });
    }

    return json(400, { error: "Unknown action." });
  } catch (e) {
    console.error("manage-users failed", e instanceof Error ? e.message : e);
    return json(500, { error: "Something went wrong. Please try again." });
  }
});

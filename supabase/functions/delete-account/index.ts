const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function env(name) {
  return Deno.env.get(name) || "";
}

function fail(status, message) {
  return new Response(JSON.stringify({ message }), { status, headers: cors });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const auth = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, {
    headers: {
      Authorization: req.headers.get("Authorization") || "",
      apikey: env("SUPABASE_ANON_KEY"),
    },
  });
  if (!auth.ok) return fail(401, "Connectez-vous pour continuer.");
  const user = await auth.json();
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const headers = {
    apikey: key,
    Authorization: `Bearer ${key}`,
    "Content-Type": "application/json",
    Prefer: "return=minimal",
  };
  const patch = (table, body) => fetch(`${env("SUPABASE_URL")}/rest/v1/${table}?id=eq.${user.id}`, {
    method: "PATCH",
    headers,
    body: JSON.stringify(body),
  });
  await patch("profiles", {
    name: "Compte supprime",
    email: null,
    phone: null,
    photo_url: null,
    push_token: null,
    blocked: true,
    deleted_at: new Date().toISOString(),
  });
  await patch("technicians", {
    name: "Compte supprime",
    bio: "",
    photo_url: null,
    available: false,
  });
  await patch("technician_private", {
    payout_phone: null,
    payout_network: null,
    id_document_path: null,
  });
  await fetch(`${env("SUPABASE_URL")}/storage/v1/object/kyc`, {
    method: "DELETE",
    headers,
    body: JSON.stringify([`${user.id}/identity.jpg`]),
  });
  await fetch(`${env("SUPABASE_URL")}/storage/v1/object/avatars`, {
    method: "DELETE",
    headers,
    body: JSON.stringify([`${user.id}/avatar.jpg`]),
  });
  const deleted = await fetch(`${env("SUPABASE_URL")}/auth/v1/admin/users/${user.id}`, {
    method: "DELETE",
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  if (!deleted.ok) return fail(500, "Suppression du compte impossible.");
  return new Response(JSON.stringify({ ok: true }), { status: 200, headers: cors });
});

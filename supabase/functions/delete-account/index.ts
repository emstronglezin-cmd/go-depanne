const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function env(name: string) {
  return Deno.env.get(name) || "";
}

function fail(status: number, message: string) {
  return new Response(JSON.stringify({ message }), { status, headers: cors });
}

async function deleteBucketPrefix(bucket: string, uid: string, key: string) {
  const base = env("SUPABASE_URL");
  const headers = {
    apikey: key,
    Authorization: `Bearer ${key}`,
    "Content-Type": "application/json",
  };
  const listRes = await fetch(`${base}/storage/v1/object/list/${bucket}`, {
    method: "POST",
    headers,
    body: JSON.stringify({ prefix: `${uid}/`, limit: 100 }),
  });
  const items = listRes.ok ? await listRes.json().catch(() => []) : [];
  const paths = Array.isArray(items)
    ? items
        .filter((item: { name?: string; id?: string | null }) => item?.name && !String(item.name).endsWith("/"))
        .map((item: { name?: string }) => `${uid}/${item.name}`)
    : [];
  if (paths.length === 0) return;
  await fetch(`${base}/storage/v1/object/${bucket}`, {
    method: "DELETE",
    headers,
    body: JSON.stringify({ prefixes: paths }),
  }).catch(() => null);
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
  const patch = (table: string, body: Record<string, unknown>) =>
    fetch(`${env("SUPABASE_URL")}/rest/v1/${table}?id=eq.${user.id}`, {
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
    id_document_front_path: null,
    id_document_back_path: null,
    kyc_front_mime: null,
    kyc_back_mime: null,
  });
  await fetch(`${env("SUPABASE_URL")}/rest/v1/device_tokens?user_id=eq.${user.id}`, {
    method: "DELETE",
    headers,
  });

  await deleteBucketPrefix("kyc", user.id, key);
  await deleteBucketPrefix("avatars", user.id, key);

  const deleted = await fetch(`${env("SUPABASE_URL")}/auth/v1/admin/users/${user.id}`, {
    method: "DELETE",
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  if (!deleted.ok) return fail(500, "Suppression du compte impossible.");
  return new Response(JSON.stringify({ ok: true }), { status: 200, headers: cors });
});

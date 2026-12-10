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

/// Supprime **tous** les fichiers d'un utilisateur, page par page.
///
/// L'ancienne version ne lisait qu'une page de 100 objets : au-delà, les fichiers
/// restaient dans le bucket après la suppression du compte (données personnelles
/// conservées indéfiniment, pièces d'identité comprises).
async function deleteBucketPrefix(bucket: string, uid: string, key: string): Promise<number> {
  const base = env("SUPABASE_URL");
  const headers = {
    apikey: key,
    Authorization: `Bearer ${key}`,
    "Content-Type": "application/json",
  };
  const pageSize = 100;
  const offset = 0;
  let removed = 0;
  // Garde-fou : 200 pages = 20 000 fichiers, très au-delà d'un usage réel.
  for (let page = 0; page < 200; page++) {
    const listRes = await fetch(`${base}/storage/v1/object/list/${bucket}`, {
      method: "POST",
      headers,
      body: JSON.stringify({ prefix: `${uid}/`, limit: pageSize, offset }),
    });
    if (!listRes.ok) break;
    const items = await listRes.json().catch(() => []);
    const paths = Array.isArray(items)
      ? items
          .filter((item: { name?: string; id?: string | null }) =>
            item?.name && !String(item.name).endsWith("/")
          )
          .map((item: { name?: string }) => `${uid}/${item.name}`)
      : [];
    if (paths.length === 0) break;

    const deletion = await fetch(`${base}/storage/v1/object/${bucket}`, {
      method: "DELETE",
      headers,
      body: JSON.stringify({ prefixes: paths }),
    });
    if (!deletion.ok) {
      // On ne prétend pas avoir tout supprimé : le compte reste marqué
      // `deleted_at` et la suppression est reprise par `cleanup-orphan-files`.
      throw new Error(`Suppression partielle dans ${bucket} (page ${page + 1}).`);
    }
    removed += paths.length;
    if (paths.length < pageSize) break;
    // Les objets supprimés libèrent la place : on relit toujours la première page.
  }
  return removed;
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

  let removedFiles = 0;
  for (const bucket of ["kyc", "avatars", "issues"]) {
    try {
      removedFiles += await deleteBucketPrefix(bucket, user.id, key);
    } catch (error) {
      // Les fichiers restants seront purgés par `cleanup-orphan-files` ; on
      // n'efface pas le compte en laissant des pièces d'identité derrière nous.
      return fail(500, (error as Error).message || "Suppression des fichiers impossible.");
    }
  }

  const deleted = await fetch(`${env("SUPABASE_URL")}/auth/v1/admin/users/${user.id}`, {
    method: "DELETE",
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  if (!deleted.ok) return fail(500, "Suppression du compte impossible.");
  return new Response(JSON.stringify({ ok: true, removedFiles }), { status: 200, headers: cors });
});

// Go Dépanne — purge des fichiers Storage (photos de panne, pièces KYC).
//
// Appelée par un cron (voir docs/SETUP.md) ou manuellement par un administrateur.
// 1. `queue_orphan_files()` remplit `storage_cleanup_queue` (SQL).
// 2. Cette fonction dépile la file et supprime réellement les objets, par lots,
//    jusqu'à épuisement, en vérifiant chaque réponse.
// 3. Elle journalise le résultat dans `storage_cleanup_log`.

import { createClient } from "jsr:@supabase/supabase-js@2";

const BATCH = 100;
const MAX_ROUNDS = 50;

type QueueRow = {
  id: string;
  bucket: string;
  object_name: string;
  reason: string;
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ message: "Méthode non autorisée." }, 405);

  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  if (!serviceKey || !supabaseUrl) {
    return json({ message: "Configuration serveur incomplète." }, 500);
  }

  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  // Authentification : soit un appel cron porteur du secret interne, soit un admin.
  const cronSecret = Deno.env.get("CLEANUP_CRON_SECRET") ?? "";
  const providedSecret = req.headers.get("x-cron-secret") ?? "";
  let callerId: string | null = null;

  if (!cronSecret || providedSecret !== cronSecret) {
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data } = await admin.auth.getUser(token);
    callerId = data.user?.id ?? null;
    if (!callerId) return json({ message: "Accès refusé." }, 401);
    const { data: profile } = await admin
      .from("profiles")
      .select("role")
      .eq("id", callerId)
      .maybeSingle();
    if (profile?.role !== "admin") return json({ message: "Réservé aux administrateurs." }, 403);
  }

  const { data: queued, error: queueError } = await admin.rpc("queue_orphan_files");
  if (queueError) {
    console.error("queue_orphan_files", queueError.message);
    return json({ message: "File de purge indisponible." }, 500);
  }

  let deletedTotal = 0;
  let failed = 0;
  const perBucket: Record<string, number> = {};

  for (let round = 0; round < MAX_ROUNDS; round++) {
    const { data: rows, error } = await admin
      .from("storage_cleanup_queue")
      .select("id,bucket,object_name,reason")
      .is("processed_at", null)
      .order("queued_at", { ascending: true })
      .limit(BATCH);

    if (error) {
      console.error("lecture file", error.message);
      break;
    }
    if (!rows || rows.length === 0) break;

    const byBucket = new Map<string, QueueRow[]>();
    for (const row of rows as QueueRow[]) {
      const list = byBucket.get(row.bucket) ?? [];
      list.push(row);
      byBucket.set(row.bucket, list);
    }

    for (const [bucket, items] of byBucket) {
      const names = items.map((item) => item.object_name);
      const { error: removeError } = await admin.storage.from(bucket).remove(names);
      if (removeError) {
        // Un échec partiel ne doit pas bloquer la file indéfiniment : on journalise
        // et on marque les entrées pour ne pas les reprendre en boucle.
        failed += items.length;
        console.error("remove", bucket, removeError.message);
        await admin
          .from("storage_cleanup_queue")
          .update({ processed_at: new Date().toISOString() })
          .in("id", items.map((item) => item.id));
        continue;
      }
      deletedTotal += items.length;
      perBucket[bucket] = (perBucket[bucket] ?? 0) + items.length;
      await admin
        .from("storage_cleanup_queue")
        .update({ processed_at: new Date().toISOString() })
        .in("id", items.map((item) => item.id));
    }
  }

  const note = `buckets=${JSON.stringify(perBucket)} échecs=${failed} déclencheur=${
    callerId ? `admin:${callerId}` : "cron"
  }`;
  for (const bucket of Object.keys(perBucket).length ? Object.keys(perBucket) : ["issues"]) {
    await admin.rpc("log_storage_cleanup", {
      p_bucket: bucket,
      p_deleted: perBucket[bucket] ?? 0,
      p_orphans: queued ?? 0,
      p_expired: 0,
      p_note: note,
    });
  }

  return json({ deleted: deletedTotal, failed, queued: queued ?? 0 });
});

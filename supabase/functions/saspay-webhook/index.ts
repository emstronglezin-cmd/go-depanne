// Go Dépanne — webhook SasPay.
//
// Règles appliquées (lot 4) :
//  * idempotence stricte : chaque événement porte une clé unique
//    (`<type>:<transaction>`), rejouer un événement ne retraite rien ;
//  * la signature HMAC est vérifiée **avant** toute lecture, avec une fenêtre de
//    5 minutes et une comparaison à temps constant ;
//  * le montant est relu chez SasPay puis comparé **exactement** au montant
//    demandé (RPC `apply_payment_success`, qui rejette aussi les doubles
//    encaissements d'une même mission) ;
//  * chaque événement est journalisé dans `saspay_events`, y compris ceux qui
//    échouent, pour pouvoir les rejouer depuis l'administration.

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

type Supa = {
  url: string;
  service: string;
};

function env(name: string): string {
  return Deno.env.get(name) || "";
}

function supa(): Supa {
  return { url: env("SUPABASE_URL"), service: env("SUPABASE_SERVICE_ROLE_KEY") };
}

async function rest(path: string, method: string, body?: unknown): Promise<unknown> {
  const { url, service } = supa();
  const response = await fetch(`${url}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: service,
      Authorization: `Bearer ${service}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  const data = text ? JSON.parse(text) : null;
  if (!response.ok) {
    const error = new Error((data as { message?: string })?.message || "Erreur base.") as Error & {
      status?: number;
      body?: unknown;
    };
    error.status = response.status;
    error.body = data;
    throw error;
  }
  return data;
}

async function row<T>(path: string): Promise<T | undefined> {
  const rows = (await rest(path, "GET")) as T[] | null;
  return rows?.[0];
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST uniquement", { status: 405 });

  const raw = await req.text();
  const signature = req.headers.get("X-Webhook-Signature") || "";
  const timestamp = req.headers.get("X-Webhook-Timestamp") || "";
  const secret = env("SASPAY_WEBHOOK_SECRET");
  if (!secret) return new Response("secret absent", { status: 412 });
  if (!(await validSignature(raw, signature, timestamp, secret))) {
    return new Response("signature invalide", { status: 401 });
  }

  let event: Record<string, unknown> = {};
  try {
    event = JSON.parse(raw);
  } catch {
    event = {};
  }
  const eventType = String(event.event || "");
  const data = (event.data || {}) as Record<string, unknown>;
  const txId = String(data.id || "");
  const handled = ["transaction.success", "transaction.failed", "transaction.cancelled"];
  if (!handled.includes(eventType) || !txId) {
    return Response.json({ ok: true, ignored: true });
  }

  // Idempotence : la clé porte le type et la transaction. Une seconde livraison
  // du même événement retombe sur la ligne existante et s'arrête là.
  const eventKey = `${eventType}:${txId}`;
  const inserted = (await rest("saspay_events", "POST", {
    event_type: eventType,
    saspay_payment_id: txId,
    event_key: eventKey,
    payload: event,
    signature_ok: true,
    status: "received",
  }).catch((error) => {
    const err = error as Error & { status?: number; body?: { code?: string } };
    // 409 sur l'index `saspay_events_key` seulement : l'événement a déjà été
    // reçu. Toute autre erreur doit remonter (sinon on perd des alertes).
    if (err.status === 409 && err.body?.code === "23505") return "duplicate";
    throw err;
  })) as unknown;

  if (inserted === "duplicate") {
    return Response.json({ ok: true, duplicate: true });
  }
  const eventRow = Array.isArray(inserted) ? (inserted[0] as { id: string }) : null;
  const eventId = eventRow?.id ?? null;

  const mark = async (status: string, extra: Record<string, unknown> = {}) => {
    if (!eventId) return;
    await rest(`saspay_events?id=eq.${eventId}`, "PATCH", {
      status,
      processed_at: new Date().toISOString(),
      ...extra,
    }).catch(() => null);
    if (["failed", "ignored"].includes(status)) {
      await rest("ops_alerts", "POST", {
        source: "saspay-webhook",
        message: `Evenement ${eventKey} : ${status} ${extra.error ?? ""}`.slice(0, 500),
      }).catch(() => null);
    }
  };

  const key = env("SASPAY_API_KEY");
  if (!key) return new Response("cle absente", { status: 412 });

  const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";

  // Le montant n'est jamais lu dans la charge utile du webhook : elle peut être
  // rejouée ou forgée. On relit chez SasPay.
  const verify = await fetch(`${base}/payments/${encodeURIComponent(txId)}/verify/`, {
    headers: { Authorization: `Bearer ${key}`, Accept: "application/json" },
  });
  const verifiedJson = await verify.json().catch(() => ({}));
  const verified = (verifiedJson.data && verifiedJson.success !== false
    ? verifiedJson.data
    : verifiedJson) as Record<string, unknown>;
  if (!verify.ok) {
    await mark("failed", { error: "verification en echec" });
    return new Response("verification en echec", { status: 502 });
  }

  const meta = (verified.metadata || data.metadata || {}) as Record<string, unknown>;
  const metaPaymentId = String(meta.paymentId || "");
  const sessionId = String(
    verified.checkout_session_id || verified.session_id || data.checkout_session_id || "",
  );

  let payment = await row<Record<string, unknown>>(
    `payments?saspay_payment_id=eq.${encodeURIComponent(txId)}&select=*&limit=1`,
  );
  if (!payment && UUID_RE.test(metaPaymentId)) {
    payment = await row<Record<string, unknown>>(
      `payments?id=eq.${metaPaymentId}&select=*&limit=1`,
    );
  }
  if (!payment && sessionId) {
    payment = await row<Record<string, unknown>>(
      `payments?saspay_session_id=eq.${encodeURIComponent(sessionId)}&select=*&limit=1`,
    );
  }
  if (!payment) {
    await mark("ignored", { error: "aucun paiement rattache" });
    return Response.json({ ok: true, pendingMatch: true });
  }

  const paymentId = String(payment.id);

  if (eventType === "transaction.failed" || eventType === "transaction.cancelled") {
    const remote = String(verified.status || "").toUpperCase();
    if (["FAILED", "CANCELLED"].includes(remote) && payment.status === "PENDING") {
      await rest(`payments?id=eq.${paymentId}`, "PATCH", {
        saspay_payment_id: payment.saspay_payment_id || txId,
        status: "FAILED",
        error: `Webhook SasPay : ${eventType}`,
      });
    }
    await mark("applied", { payment_id: paymentId, error: null });
    return Response.json({ ok: true, failed: true });
  }

  const seen = Math.round(
    Number(verified.requested_amount || verified.amount || verified.net_amount) || 0,
  );
  const remoteStatus = String(verified.status || "").toUpperCase();
  if (remoteStatus !== "SUCCESS") {
    await mark("failed", { error: `statut distant ${remoteStatus || "inconnu"}`, payment_id: paymentId });
    return new Response("verification en echec", { status: 409 });
  }
  if (seen !== Number(payment.amount)) {
    // Sous-paiement, devise différente ou double encaissement : on ne valide pas.
    await mark("failed", {
      error: `montant ${seen} different du montant demande ${payment.amount}`,
      payment_id: paymentId,
    });
    return new Response("montant inattendu", { status: 409 });
  }

  const applied = await rest("rpc/apply_payment_success", "POST", {
    p_payment_id: paymentId,
    p_status: "SUCCESS",
    p_amount: seen,
    p_reference: verified.reference || null,
    p_saspay_id: verified.id || txId,
  }).catch((error) => {
    const message = (error as Error).message;
    return { error: message } as { error: string };
  });

  if (applied && typeof applied === "object" && "error" in (applied as Record<string, unknown>)) {
    const message = String((applied as { error: string }).error);
    await mark("failed", { error: message.slice(0, 300), payment_id: paymentId });
    // 409 : conflit métier définitif (déjà réglé, montant, transaction réutilisée).
    return new Response("application paiement en echec", {
      status: /deja|déjà|montant|transaction/i.test(message) ? 409 : 500,
    });
  }

  await mark("applied", {
    payment_id: paymentId,
    error: null,
  });
  await rest(`payments?id=eq.${paymentId}`, "PATCH", {
    webhook_event_key: eventKey,
    provider_status: remoteStatus,
  }).catch(() => null);

  return Response.json({ ok: true });
});

async function validSignature(
  rawBody: string,
  signature: string,
  timestamp: string,
  secret: string,
): Promise<boolean> {
  if (!signature || !timestamp || !secret) return false;
  const ts = Number(timestamp);
  // Fenêtre stricte : un rejeu tardif est refusé même si la signature est bonne.
  if (!Number.isFinite(ts) || Math.abs(Math.floor(Date.now() / 1000) - ts) > 300) return false;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`${timestamp}.${rawBody}`),
  );
  const expected = [...new Uint8Array(mac)].map((b) => b.toString(16).padStart(2, "0")).join("");
  if (expected.length !== signature.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ signature.charCodeAt(i);
  return diff === 0;
}

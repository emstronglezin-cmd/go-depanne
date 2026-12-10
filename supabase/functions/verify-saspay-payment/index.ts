const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function ok(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: cors });
}
function fail(status: number, message: string) {
  return new Response(JSON.stringify({ message }), { status, headers: cors });
}
function env(name: string) {
  return Deno.env.get(name) || "";
}
async function requireUser(req: Request) {
  const response = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, {
    headers: {
      Authorization: req.headers.get("Authorization") || "",
      apikey: env("SUPABASE_ANON_KEY"),
    },
  });
  if (!response.ok) {
    const error = new Error("Connectez-vous pour continuer.") as Error & { status?: number };
    error.status = 401;
    throw error;
  }
  return response.json();
}
async function rest(path: string, method: string, body?: unknown) {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: env("SUPABASE_SERVICE_ROLE_KEY"),
      Authorization: `Bearer ${env("SUPABASE_SERVICE_ROLE_KEY")}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  const data = text ? JSON.parse(text) : null;
  if (!response.ok) {
    const error = new Error(data?.message || "Erreur base.") as Error & { status?: number };
    error.status = response.status;
    throw error;
  }
  return data;
}
async function saspay(apiKey: string, method: string, path: string) {
  const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const response = await fetch(`${base}${path}`, {
    method,
    headers: { Authorization: `Bearer ${apiKey}`, Accept: "application/json" },
  });
  const text = await response.text();
  let json: Record<string, unknown> = {};
  try { json = text ? JSON.parse(text) : {}; } catch { json = { message: text }; }
  const data = (json && json.data && json.success !== false ? json.data : (json || {})) as Record<string, unknown>;
  if (!response.ok || json.success === false) {
    const errBody = (json.error || data || json) as Record<string, unknown>;
    const message = errBody.detail || errBody.message || json.message || "SasPay a refuse l'operation.";
    const error = new Error(typeof message === "string" ? message : "SasPay a refuse l'operation.") as Error & { status?: number };
    error.status = response.status || 400;
    throw error;
  }
  return data;
}
function parseAmount(raw: unknown) {
  const value = Number(raw);
  return Number.isFinite(value) ? Math.round(value) : 0;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const user = await requireUser(req);
    const body = await req.json().catch(() => ({}));
    if (!UUID_RE.test(String(body.paymentId || ""))) return fail(400, "Paiement manquant ou invalide.");
    const key = env("SASPAY_API_KEY");
    if (!key) return fail(412, "Cle SasPay absente du serveur.");
    const payment = (await rest(`payments?id=eq.${body.paymentId}&select=*`, "GET"))?.[0];
    if (!payment) return fail(404, "Paiement introuvable.");
    const profile = (await rest(`profiles?id=eq.${user.id}&select=role,blocked`, "GET"))?.[0];
    const adminUser = profile?.role === "admin" && profile?.blocked !== true;
    if (payment.uid !== user.id && !adminUser) return fail(403, "Ce paiement ne vous appartient pas.");

    if (payment.status === "SUCCESS") {
      return ok({ paid: true, status: "SUCCESS", amount: payment.amount, type: payment.type });
    }

    const verified = await verifyStored(key, payment);
    const remoteStatus = String(verified.transaction_status || verified.status || "PENDING").toUpperCase();
    const seen = parseAmount(verified.requested_amount || verified.amount || verified.net_amount);
    // Montant exact : un encaissement partiel ou une devise differente ne doit
    // jamais valider le paiement. `apply_payment_success` applique la meme regle.
    const success = remoteStatus === "SUCCESS" && seen === payment.amount;

    if (verified.transaction_id && !payment.saspay_payment_id) {
      await rest(`payments?id=eq.${payment.id}`, "PATCH", {
        saspay_payment_id: String(verified.transaction_id),
      });
    }

    if (remoteStatus === "SUCCESS" && seen !== payment.amount) {
      await rest("ops_alerts", "POST", {
        source: "saspay-verify",
        message: `Montant inattendu pour le paiement ${payment.id} : demande ${payment.amount}, recu ${seen}.`,
      }).catch(() => null);
      return fail(409, "Le montant encaisse ne correspond pas au montant demande. Contactez le support.");
    }

    if (success) {
      await rest("rpc/apply_payment_success", "POST", {
        p_payment_id: payment.id,
        p_status: "SUCCESS",
        p_amount: seen,
        p_reference: verified.reference || null,
        p_saspay_id: verified.id || verified.transaction_id || payment.saspay_payment_id,
      });
      return ok({ paid: true, status: "SUCCESS", amount: payment.amount, type: payment.type });
    }

    if (["FAILED", "CANCELLED", "EXPIRED"].includes(remoteStatus) && payment.status === "PENDING") {
      await rest(`payments?id=eq.${payment.id}`, "PATCH", {
        status: "FAILED",
        error: `Statut SasPay : ${remoteStatus}`,
      });
    }

    return ok({ paid: false, status: remoteStatus, amount: payment.amount, type: payment.type });
  } catch (error) {
    const err = error as Error & { status?: number };
    return fail(err.status || 500, err.message || "Verification impossible.");
  }
});

async function verifyStored(key: string, payment: Record<string, unknown>) {
  if (payment.saspay_payment_id) {
    return saspay(key, "GET", `/payments/${payment.saspay_payment_id}/verify/`);
  }
  if (payment.saspay_session_id) {
    const session = await saspay(key, "GET", `/checkout-sessions/${payment.saspay_session_id}/status/`);
    if (session.transaction_id) {
      const txStatus = String(session.transaction_status || "").toUpperCase();
      if (txStatus === "SUCCESS" || txStatus === "FAILED" || txStatus === "CANCELLED") {
        const verified = await saspay(key, "GET", `/payments/${session.transaction_id}/verify/`);
        return { ...verified, id: verified.id || session.transaction_id, transaction_id: session.transaction_id };
      }
    }
    return session;
  }
  const error = new Error("Aucun identifiant SasPay a verifier.") as Error & { status?: number };
  error.status = 412;
  throw error;
}

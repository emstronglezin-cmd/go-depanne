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
async function saspay(apiKey: string, method: string, path: string, body?: unknown) {
  const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const headers: Record<string, string> = { Authorization: `Bearer ${apiKey}`, Accept: "application/json" };
  if (body) headers["Content-Type"] = "application/json";
  const response = await fetch(`${base}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const user = await requireUser(req);
    const body = await req.json().catch(() => ({}));
    if (!UUID_RE.test(String(body.paymentId || "")) || !body.otp) {
      return fail(400, "Paiement ou code OTP manquant.");
    }
    const key = env("SASPAY_API_KEY");
    if (!key) return fail(412, "Cle SasPay absente du serveur.");
    const payment = (await rest(`payments?id=eq.${body.paymentId}&select=*`, "GET"))?.[0];
    if (!payment) return fail(404, "Paiement introuvable.");
    if (payment.uid !== user.id) return fail(403, "Ce paiement ne vous appartient pas.");
    if (!payment.saspay_payment_id) return fail(412, "Aucun paiement SasPay a confirmer.");

    const result = await saspay(key, "POST", `/payments/${payment.saspay_payment_id}/confirm-otp/`, {
      otp: String(body.otp).trim(),
    });

    const verified = await saspay(key, "GET", `/payments/${payment.saspay_payment_id}/verify/`);
    const seen = Math.round(Number(verified.requested_amount || verified.amount || verified.net_amount) || 0);
    const paid = String(verified.status || "").toUpperCase() === "SUCCESS" && seen === payment.amount;
    if (paid) {
      await rest("rpc/apply_payment_success", "POST", {
        p_payment_id: payment.id,
        p_status: "SUCCESS",
        p_amount: seen,
        p_reference: verified.reference || null,
        p_saspay_id: verified.id || payment.saspay_payment_id,
      });
    }
    return ok({
      paymentId: payment.id,
      status: verified.status || result.status || "PENDING",
      confirmed: true,
      paid,
    });
  } catch (error) {
    const err = error as Error & { status?: number };
    return fail(err.status || 500, err.message || "Confirmation impossible.");
  }
});

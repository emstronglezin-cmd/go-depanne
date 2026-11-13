
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};
function ok(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: cors });
}
function fail(status, message) {
  return new Response(JSON.stringify({ message }), { status, headers: cors });
}
function env(name) {
  return Deno.env.get(name) || "";
}
async function requireUser(req) {
  const response = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, {
    headers: {
      Authorization: req.headers.get("Authorization") || "",
      apikey: env("SUPABASE_ANON_KEY"),
    },
  });
  if (!response.ok) {
    const error = new Error("Connectez-vous pour continuer.");
    error.status = 401;
    throw error;
  }
  return response.json();
}
async function rest(path, method, body) {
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
    const error = new Error(data?.message || "Erreur base.");
    error.status = response.status;
    throw error;
  }
  return data;
}
async function saspay(apiKey, method, path, body, idempotencyKey) {
  const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const headers = { Authorization: `Bearer ${apiKey}`, Accept: "application/json" };
  if (body) headers["Content-Type"] = "application/json";
  if (idempotencyKey) headers["Idempotency-Key"] = idempotencyKey;
  const response = await fetch(`${base}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  let json = {};
  try { json = text ? JSON.parse(text) : {}; } catch { json = { message: text }; }
  const data = json && json.data && json.success !== false ? json.data : (json || {});
  if (!response.ok || json.success === false) {
    const errBody = json.error || data || json;
    const message = errBody.detail || errBody.message || json.message || "SasPay a refuse l'operation.";
    const error = new Error(typeof message === "string" ? message : "SasPay a refuse l'operation.");
    error.code = String(errBody.code || json.code || "saspay_error");
    error.status = response.status || 400;
    throw error;
  }
  return data;
}
function commissionOf(amount, rate) {
  const value = Number(amount);
  const ratio = Number(rate);
  if (!Number.isFinite(value) || !Number.isFinite(ratio) || value <= 0 || ratio <= 0) return 0;
  return Math.round(value * ratio);
}
function toSaspayAmount(amount) {
  const value = Math.round(Number(amount));
  if (!Number.isFinite(value) || value < 100) {
    const error = new Error("Montant trop faible pour SasPay.");
    error.status = 400;
    throw error;
  }
  return `${value}.00`;
}
function parseAmount(raw) {
  const value = Number(raw);
  return Number.isFinite(value) ? Math.round(value) : 0;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const user = await requireUser(req);
    const body = await req.json().catch(() => ({}));
    if (!body.paymentId || !body.otp) return fail(400, "Paiement ou code OTP manquant.");
    const key = env("SASPAY_API_KEY");
    if (!key) return fail(412, "Cle SasPay absente du serveur.");
    const payment = (await rest(`payments?id=eq.${body.paymentId}&select=*`, "GET"))?.[0];
    if (!payment) return fail(404, "Paiement introuvable.");
    if (payment.uid !== user.id) return fail(403, "Ce paiement ne vous appartient pas.");
    if (!payment.saspay_payment_id) return fail(412, "Aucun paiement SasPay a confirmer.");
    const result = await saspay(key, "POST", `/payments/${payment.saspay_payment_id}/confirm-otp/`, { otp: String(body.otp) });
    return ok({ paymentId: payment.id, status: result.status || "PENDING", confirmed: true });
  } catch (error) {
    return fail(error.status || 500, error.message || "Confirmation impossible.");
  }
});

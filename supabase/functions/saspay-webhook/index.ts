const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST uniquement", { status: 405 });
  const raw = await req.text();
  const signature = req.headers.get("X-Webhook-Signature") || "";
  const timestamp = req.headers.get("X-Webhook-Timestamp") || "";
  const secret = Deno.env.get("SASPAY_WEBHOOK_SECRET") || "";
  if (!(await validSignature(raw, signature, timestamp, secret))) {
    return new Response("signature invalide", { status: 401 });
  }

  let event: Record<string, unknown> = {};
  try { event = JSON.parse(raw); } catch { event = {}; }
  const eventType = String(event.event || "");
  const data = (event.data || {}) as Record<string, unknown>;
  const txId = String(data.id || "");
  if (!["transaction.success", "transaction.failed", "transaction.cancelled"].includes(eventType) || !txId) {
    return Response.json({ ok: true, ignored: true });
  }

  const key = Deno.env.get("SASPAY_API_KEY") || "";
  if (!key) return new Response("cle absente", { status: 412 });
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  const url = Deno.env.get("SUPABASE_URL") || "";
  const base = Deno.env.get("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";

  const verify = await fetch(`${base}/payments/${encodeURIComponent(txId)}/verify/`, {
    headers: { Authorization: `Bearer ${key}`, Accept: "application/json" },
  });
  const verifiedJson = await verify.json().catch(() => ({}));
  const verified = (verifiedJson.data && verifiedJson.success !== false ? verifiedJson.data : verifiedJson) as Record<string, unknown>;
  if (!verify.ok) return new Response("verification en echec", { status: 502 });

  const supaHeaders = { apikey: service, Authorization: `Bearer ${service}`, "Content-Type": "application/json" };
  let payment = (await (await fetch(
    `${url}/rest/v1/payments?saspay_payment_id=eq.${encodeURIComponent(txId)}&select=*&limit=1`,
    { headers: supaHeaders },
  )).json())?.[0];

  const meta = (verified.metadata || data.metadata || {}) as Record<string, unknown>;
  const metaPaymentId = String(meta.paymentId || "");
  if (!payment && UUID_RE.test(metaPaymentId)) {
    payment = (await (await fetch(
      `${url}/rest/v1/payments?id=eq.${metaPaymentId}&select=*&limit=1`,
      { headers: supaHeaders },
    )).json())?.[0];
  }
  const sessionId = String(verified.checkout_session_id || verified.session_id || data.checkout_session_id || "");
  if (!payment && sessionId) {
    payment = (await (await fetch(
      `${url}/rest/v1/payments?saspay_session_id=eq.${encodeURIComponent(sessionId)}&select=*&limit=1`,
      { headers: supaHeaders },
    )).json())?.[0];
  }

  if (!payment) return Response.json({ ok: true, pendingMatch: true });

  if (eventType === "transaction.failed" || eventType === "transaction.cancelled") {
    const remote = String(verified.status || "").toUpperCase();
    if (["FAILED", "CANCELLED"].includes(remote) && payment.status === "PENDING") {
      await fetch(`${url}/rest/v1/payments?id=eq.${payment.id}`, {
        method: "PATCH",
        headers: supaHeaders,
        body: JSON.stringify({
          saspay_payment_id: payment.saspay_payment_id || txId,
          status: "FAILED",
          error: `Webhook SasPay : ${eventType}`,
        }),
      });
    }
    return Response.json({ ok: true, failed: true });
  }

  const seen = Math.round(Number(verified.requested_amount || verified.amount || verified.net_amount) || 0);
  if (String(verified.status || "").toUpperCase() !== "SUCCESS" || seen < payment.amount) {
    return new Response("verification en echec", { status: 500 });
  }

  const applied = await fetch(`${url}/rest/v1/rpc/apply_payment_success`, {
    method: "POST",
    headers: supaHeaders,
    body: JSON.stringify({
      p_payment_id: payment.id,
      p_status: "SUCCESS",
      p_amount: seen,
      p_reference: verified.reference || null,
      p_saspay_id: verified.id || txId,
    }),
  });
  if (!applied.ok) return new Response("application paiement en echec", { status: 500 });
  return Response.json({ ok: true });
});

async function validSignature(rawBody: string, signature: string, timestamp: string, secret: string) {
  if (!signature || !timestamp || !secret) return false;
  const ts = Number(timestamp);
  if (!Number.isFinite(ts) || Math.abs(Math.floor(Date.now() / 1000) - ts) > 300) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${timestamp}.${rawBody}`));
  const expected = [...new Uint8Array(mac)].map((b) => b.toString(16).padStart(2, "0")).join("");
  if (expected.length !== signature.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ signature.charCodeAt(i);
  return diff === 0;
}

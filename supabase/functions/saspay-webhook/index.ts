
Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST uniquement", { status: 405 });
  const raw = await req.text();
  const signature = req.headers.get("X-Webhook-Signature") || "";
  const timestamp = req.headers.get("X-Webhook-Timestamp") || "";
  const secret = Deno.env.get("SASPAY_WEBHOOK_SECRET") || "";
  if (!(await validSignature(raw, signature, timestamp, secret))) {
    return new Response("signature invalide", { status: 401 });
  }
  let event = {};
  try { event = JSON.parse(raw); } catch { event = {}; }
  const data = event.data || {};
  if (event.event !== "transaction.success" || !data.id) {
    return Response.json({ ok: true, ignored: true });
  }
  const key = Deno.env.get("SASPAY_API_KEY") || "";
  if (!key) return new Response("cle absente", { status: 412 });
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  const url = Deno.env.get("SUPABASE_URL") || "";
  const foundRes = await fetch(`${url}/rest/v1/payments?saspay_payment_id=eq.${data.id}&select=*&limit=1`, {
    headers: { apikey: service, Authorization: `Bearer ${service}` },
  });
  const found = await foundRes.json();
  const payment = found?.[0];
  if (!payment) return Response.json({ ok: true, pendingMatch: true });
  const base = Deno.env.get("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const verify = await fetch(`${base}/payments/${data.id}/verify/`, {
    headers: { Authorization: `Bearer ${key}`, Accept: "application/json" },
  });
  const verifiedJson = await verify.json().catch(() => ({}));
  const verified = verifiedJson.data && verifiedJson.success !== false ? verifiedJson.data : verifiedJson;
  const seen = Math.round(Number(verified.requested_amount || verified.amount || verified.net_amount) || 0);
  if (!verify.ok || String(verified.status || "").toUpperCase() !== "SUCCESS" || seen < payment.amount) {
    return new Response("verification en echec", { status: 500 });
  }
  const applied = await fetch(`${url}/rest/v1/rpc/apply_payment_success`, {
    method: "POST",
    headers: {
      apikey: service,
      Authorization: `Bearer ${service}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      p_payment_id: payment.id,
      p_status: "SUCCESS",
      p_amount: seen,
      p_reference: verified.reference || null,
      p_saspay_id: verified.id || data.id,
    }),
  });
  if (!applied.ok) return new Response("verification en echec", { status: 500 });
  return Response.json({ ok: true });
});
async function validSignature(rawBody, signature, timestamp, secret) {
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

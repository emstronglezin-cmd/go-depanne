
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
    const key = env("SASPAY_API_KEY");
    if (!key) return fail(412, "Cle SasPay absente du serveur.");
    const body = await req.json().catch(() => ({}));
    const profileRows = await rest(`profiles?id=eq.${user.id}&select=*`, "GET");
    const profile = profileRows?.[0];
    if (!profile) return fail(412, "Profil incomplet.");
    if (profile.blocked) return fail(403, "Compte suspendu.");
    const settings = (await rest("settings?id=eq.monetization&select=*", "GET"))?.[0] || {};
    const type = String(body.type || "");
    const method = body.method === "softpay" ? "softpay" : "checkout";
    if (!["mission_full", "commission", "subscription", "boost"].includes(type)) {
      return fail(400, "Type de paiement inconnu.");
    }
    if ((type === "subscription" || type === "boost") && settings.allow_in_app_digital_saspay !== true) {
      return fail(412, "Ce pack numerique se vend via le store, pas via SasPay, tant que l'option n'est pas activee.");
    }
    let amount = 0, mission = null, commissionAmount = 0, net = 0, days = 0;
    if (type === "mission_full" || type === "commission") {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(String(body.missionId || ""))) {
        return fail(400, "Mission manquante.");
      }
      mission = (await rest(`missions?id=eq.${body.missionId}&select=*`, "GET"))?.[0];
      if (!mission) return fail(404, "Mission introuvable.");
      if (mission.client_id !== user.id && mission.technician_id !== user.id) {
        return fail(403, "Cette mission ne vous concerne pas.");
      }
      if (mission.status !== "completed") return fail(412, "L'intervention doit etre terminee avant le paiement.");
      const price = Number(mission.agreed_price || mission.indicative_price || 0);
      const tech = mission.technician_id
        ? (await rest(`technicians?id=eq.${mission.technician_id}&select=premium_until`, "GET"))?.[0]
        : null;
      const premium = tech?.premium_until && new Date(tech.premium_until) > new Date();
      const rate = premium ? Number(settings.premium_commission_rate ?? 0.07) : Number(settings.commission_rate ?? 0.1);
      commissionAmount = commissionOf(price, rate);
      net = Math.max(0, Math.round(price) - commissionAmount);
      amount = type === "commission" ? commissionAmount : price;
      if (type === "mission_full" && mission.client_id !== user.id) return fail(403, "Seul le client regle l'intervention.");
      if (type === "commission" && mission.technician_id !== user.id) return fail(403, "Seul le depanneur regle la commission.");
      if ((mission.payment_status === "paid" || mission.payment_status === "cash") && type === "mission_full") {
        return fail(409, "Cette intervention est deja reglee.");
      }
      if (!/^[0-9a-f-]{36}$/i.test(String(mission.id))) return fail(400, "Mission invalide.");
      const existing = await rest(`payments?mission_id=eq.${mission.id}&type=eq.${encodeURIComponent(type)}&status=in.(PENDING,SUCCESS)&select=id,status,checkout_url,instructions,saspay_payment_id&limit=1`, "GET");
      const open = existing?.[0];
      if (open?.status === "SUCCESS") return fail(409, "Cette intervention est deja payee.");
      if (open?.status === "PENDING" && (open.checkout_url || open.saspay_payment_id)) {
        return ok({
          paymentId: open.id,
          checkoutUrl: open.checkout_url || "",
          instructions: open.instructions || "",
          status: "PENDING",
          reused: true,
        });
      }
      if (open?.status === "PENDING") {
        await rest(`payments?id=eq.${open.id}`, "PATCH", { status: "FAILED", error: "Reprise sans identifiant SasPay." });
      }
    } else if (profile.role !== "technician") {
      return fail(403, "Reserve aux depanneurs.");
    } else if (type === "subscription") {
      amount = Number(settings.premium_price ?? 5000);
      days = Number(settings.premium_days ?? 30);
    } else {
      amount = Number(settings.boost_price ?? 2000);
      days = Number(settings.boost_days ?? 7);
    }
    const payment = (await rest("payments", "POST", {
      uid: user.id,
      type,
      mission_id: mission?.id || null,
      amount,
      currency: "XOF",
      commission_amount: commissionAmount,
      technician_net: net,
      premium_rate: settings.premium_commission_rate ?? 0.07,
      days,
      status: "PENDING",
      method,
    }))?.[0];
    if (!payment?.id) return fail(500, "Paiement impossible.");
    try {
      const phone = String(body.phone || profile.phone || "");
      let result;
      if (method === "softpay") {
        if (!/^\+226\d{8}$/.test(phone)) return fail(400, "Numero burkinabe invalide.");
        if (!body.network) return fail(400, "Choisissez un reseau Mobile Money.");
        const parts = String(profile.name || "Client Go").trim().split(/\s+/);
        const payload = {
          amount: toSaspayAmount(amount),
          currency: "XOF",
          country: "BF",
          network: body.network,
          description: `Go Depanne ${payment.id}`,
          customer: {
            email: profile.email || `client+${user.id}@godepanne.bf`,
            first_name: parts[0] || "Client",
            last_name: parts.slice(1).join(" ") || "GoDepanne",
            phone,
          },
          metadata: { paymentId: payment.id, type },
        };
        if (body.otp) payload.otp = String(body.otp);
        result = await saspay(key, "POST", "/payments/softpay/", payload, crypto.randomUUID());
        await rest(`payments?id=eq.${payment.id}`, "PATCH", {
          saspay_payment_id: result.id || null,
          checkout_url: result.checkout_url || "",
          instructions: result.instructions || "",
        });
        return ok({
          paymentId: payment.id,
          checkoutUrl: result.checkout_url || "",
          instructions: result.instructions || "",
          status: result.status || "PENDING",
        });
      }
      const checkout = {
        amount: toSaspayAmount(amount),
        currency: "XOF",
        country: "BF",
        description: `Go Depanne ${payment.id}`,
        customer_email: profile.email || `client+${user.id}@godepanne.bf`,
        customer_name: profile.name || "Client Go Depanne",
        metadata: { paymentId: payment.id, type },
      };
      if (phone) checkout.customer_phone = phone;
      result = await saspay(key, "POST", "/checkout-sessions/", checkout, crypto.randomUUID());
      await rest(`payments?id=eq.${payment.id}`, "PATCH", {
        saspay_session_id: result.id || null,
        checkout_url: result.checkout_url || "",
      });
      return ok({
        paymentId: payment.id,
        checkoutUrl: result.checkout_url || "",
        status: result.status || "PENDING",
      });
    } catch (error) {
      await rest(`payments?id=eq.${payment.id}`, "PATCH", { status: "FAILED", error: error.message });
      if (error.code === "prepayment_otp_missing") return fail(412, "Ce reseau demande un code OTP avant le paiement.");
      return fail(error.status || 500, error.message || "Paiement impossible.");
    }
  } catch (error) {
    return fail(error.status || 500, error.message || "Paiement impossible.");
  }
});

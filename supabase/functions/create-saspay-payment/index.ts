const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function ok(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: cors });
}
function fail(status: number, message: string, extra?: Record<string, unknown>) {
  return new Response(JSON.stringify({ message, ...(extra || {}) }), { status, headers: cors });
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
async function saspay(apiKey: string, method: string, path: string, body?: unknown, idempotencyKey?: string) {
  const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const headers: Record<string, string> = { Authorization: `Bearer ${apiKey}`, Accept: "application/json" };
  if (body) headers["Content-Type"] = "application/json";
  if (idempotencyKey) headers["Idempotency-Key"] = idempotencyKey;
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
    const error = new Error(typeof message === "string" ? message : "SasPay a refuse l'operation.") as Error & { code?: string; status?: number };
    error.code = String(errBody.code || json.code || "saspay_error");
    error.status = response.status || 400;
    throw error;
  }
  return data;
}
function commissionOf(amount: number, rate: number) {
  const value = Number(amount);
  const ratio = Number(rate);
  if (!Number.isFinite(value) || !Number.isFinite(ratio) || value <= 0 || ratio <= 0) return 0;
  return Math.round(value * ratio);
}
function toSaspayAmount(amount: number) {
  const value = Math.round(Number(amount));
  if (!Number.isFinite(value) || value < 100) {
    const error = new Error(`Montant minimum SasPay : 100 F CFA (reçu : ${value} F CFA).`) as Error & { status?: number };
    error.status = 400;
    throw error;
  }
  return `${value}.00`;
}
/// Origines autorisées à vendre les packs numériques (espace web professionnel).
/// Liste blanche exacte : un domaine voisin comme `go-depanne-espace-x.vercel.app`
/// ne doit pas pouvoir se faire passer pour le portail.
function portalOrigins(): string[] {
  const configured = (env("PORTAL_ORIGIN") || "")
    .split(",")
    .map((value) => value.trim().replace(/\/$/, ""))
    .filter((value) => value.startsWith("https://"));
  return configured.length ? configured : ["https://go-depanne-espace.vercel.app"];
}

function isAllowedWebPortal(req: Request, source: string): string {
  if (source !== "web_portal") return "";
  const origin = (req.headers.get("origin") || "").replace(/\/$/, "");
  return portalOrigins().includes(origin) ? origin : "";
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
    const sourceRaw = String(body.source || "app");
    const portalOrigin = isAllowedWebPortal(req, sourceRaw);
    const source = portalOrigin ? "web_portal" : "app";

    if (!["mission_full", "commission", "subscription", "boost"].includes(type)) {
      return fail(400, "Type de paiement inconnu.");
    }

    const rawIdem = typeof body.idempotencyKey === "string" ? body.idempotencyKey.trim() : "";
    const idempotencyKey = /^[A-Za-z0-9_-]{8,80}$/.test(rawIdem) ? rawIdem : "";
    if (idempotencyKey) {
      const dup = (await rest(
        `payments?uid=eq.${user.id}&idempotency_key=eq.${encodeURIComponent(idempotencyKey)}&select=id,status,checkout_url,instructions,saspay_payment_id,saspay_session_id&limit=1`,
        "GET",
      ))?.[0];
      if (dup?.status === "SUCCESS") {
        return ok({ paymentId: dup.id, status: "SUCCESS", alreadyPaid: true, reused: true });
      }
      if (dup?.status === "PENDING" && (dup.checkout_url || dup.saspay_payment_id || dup.saspay_session_id)) {
        return ok({
          paymentId: dup.id,
          checkoutUrl: dup.checkout_url || "",
          instructions: dup.instructions || "",
          status: "PENDING",
          reused: true,
        });
      }
    }

    if (type === "subscription" || type === "boost") {
      // Lot 4 : l'application mobile ne vend plus aucun avantage numerique
      // (les boutiques l'interdisent hors achat integre). Seul l'espace web
      // professionnel peut initier ces paiements, et le montant reste fixe
      // par les reglages serveur.
      if (source !== "web_portal") {
        return fail(403, "Les packs numeriques sont vendus uniquement depuis l'espace professionnel sur le web.");
      }
      if (type === "subscription" && settings.premium_enabled === false) {
        return fail(412, "Le pack Premium est actuellement desactive.");
      }
      if (type === "boost" && settings.boost_enabled === false) {
        return fail(412, "La mise en avant est actuellement desactivee.");
      }
    }

    let amount = 0;
    let mission: Record<string, unknown> | null = null;
    let commissionAmount = 0;
    let net = 0;
    let days = 0;

    if (type === "mission_full") {
      if (!UUID_RE.test(String(body.missionId || ""))) {
        return fail(400, "Mission manquante.");
      }
      mission = (await rest(`missions?id=eq.${body.missionId}&select=*`, "GET"))?.[0];
      if (!mission) return fail(404, "Mission introuvable.");
      if (mission.client_id !== user.id) return fail(403, "Seul le client regle l'intervention.");
      if (mission.status !== "completed") return fail(412, "L'intervention doit etre terminee avant le paiement.");
      if (mission.payment_status === "paid" || mission.payment_status === "cash") {
        return fail(409, "Cette intervention est deja reglee.");
      }
      const price = Number(mission.agreed_price || mission.indicative_price || 0);
      const tech = mission.technician_id
        ? (await rest(`technicians?id=eq.${mission.technician_id}&select=premium_until`, "GET"))?.[0]
        : null;
      const premium = tech?.premium_until && new Date(tech.premium_until) > new Date();
      const rate = premium ? Number(settings.premium_commission_rate ?? 0.03) : Number(settings.commission_rate ?? 0.05);
      commissionAmount = commissionOf(price, rate);
      net = Math.max(0, Math.round(price) - commissionAmount);
      amount = Math.round(price);

      const open = (await rest(
        `payments?mission_id=eq.${mission.id}&type=eq.mission_full&status=in.(PENDING,SUCCESS)&select=id,status,checkout_url,instructions,saspay_payment_id&limit=1`,
        "GET",
      ))?.[0];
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
    } else if (type === "commission") {
      if (profile.role !== "technician") return fail(403, "Reserve aux depanneurs.");
      if (body.missionId) {
        if (!UUID_RE.test(String(body.missionId))) return fail(400, "Identifiant de mission invalide.");
        mission = (await rest(`missions?id=eq.${body.missionId}&select=*`, "GET"))?.[0];
        if (!mission) return fail(404, "Mission introuvable.");
        if (mission.technician_id !== user.id) return fail(403, "Seul le depanneur regle cette commission.");
        if (mission.status !== "completed") return fail(412, "Mission non terminee.");
        if (mission.commission_paid === true) return fail(409, "Commission deja reglee pour cette intervention.");
        const price = Number(mission.agreed_price || mission.indicative_price || 0);
        const tech = (await rest(`technicians?id=eq.${user.id}&select=premium_until`, "GET"))?.[0];
        const premium = tech?.premium_until && new Date(tech.premium_until) > new Date();
        const rate = premium ? Number(settings.premium_commission_rate ?? 0.03) : Number(settings.commission_rate ?? 0.05);
        commissionAmount = Number(mission.commission_amount || commissionOf(price, rate));
        amount = Math.round(commissionAmount);

        const open = (await rest(
          `payments?mission_id=eq.${mission.id}&type=eq.commission&status=in.(PENDING,SUCCESS)&select=id,status,checkout_url,instructions,saspay_payment_id&limit=1`,
          "GET",
        ))?.[0];
        if (open?.status === "SUCCESS") return fail(409, "Commission deja reglee.");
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
      } else {
        const priv = (await rest(`technician_private?id=eq.${user.id}&select=commission_due`, "GET"))?.[0];
        const due = Math.round(Number(priv?.commission_due || 0));
        if (due <= 0) return fail(412, "Aucune commission due a regler.");
        const requested = Number(body.amount || due);
        if (settings.allow_partial_commission_settlement === false && Math.round(requested) < due) {
          return fail(400, `Reglement integral requis : ${due} F CFA.`);
        }
        amount = Math.min(due, Math.round(requested));
        if (amount < 100) {
          return fail(412, `Le minimum SasPay est de 100 F CFA (solde actuel : ${due} F CFA).`);
        }

        const open = (await rest(
          `payments?uid=eq.${user.id}&type=eq.commission&mission_id=is.null&status=eq.PENDING&select=id,status,amount,checkout_url,instructions,saspay_payment_id&limit=1`,
          "GET",
        ))?.[0];
        if (open && (open.checkout_url || open.saspay_payment_id) && open.amount === amount) {
          return ok({
            paymentId: open.id,
            checkoutUrl: open.checkout_url || "",
            instructions: open.instructions || "",
            status: "PENDING",
            reused: true,
          });
        }
        if (open) {
          await rest(`payments?id=eq.${open.id}`, "PATCH", { status: "FAILED", error: "Nouveau reglement initie." });
        }
      }
    } else if (profile.role !== "technician") {
      return fail(403, "Reserve aux depanneurs.");
    } else {
      const tech = (await rest(`technicians?id=eq.${user.id}&select=verified`, "GET"))?.[0];
      if (!tech || tech.verified !== true) {
        return fail(412, "Faites d'abord valider votre dossier KYC avant d'activer un pack.");
      }
      if (type === "subscription") {
        amount = Math.round(Number(settings.premium_price ?? 5000));
        days = Math.round(Number(settings.premium_days ?? 30));
      } else {
        amount = Math.round(Number(settings.boost_price ?? 2000));
        days = Math.round(Number(settings.boost_days ?? 7));
      }
    }

    let payment: Record<string, unknown> | undefined;
    try {
      payment = (await rest("payments", "POST", {
      uid: user.id,
      type,
      mission_id: (mission?.id as string) || null,
      amount,
      currency: "XOF",
      commission_amount: commissionAmount,
      technician_net: net,
      premium_rate: settings.premium_commission_rate ?? 0.03,
      days,
      status: "PENDING",
      method,
      source,
        idempotency_key: idempotencyKey || null,
      }))?.[0];
    } catch (error) {
      // Deux clics simultanes avec la meme cle : l'index unique a tranche, on
      // renvoie le paiement deja cree au lieu de creer un doublon.
      const err = error as Error & { status?: number };
      if (idempotencyKey && err.status === 409) {
        const existing = (await rest(
          `payments?uid=eq.${user.id}&idempotency_key=eq.${encodeURIComponent(idempotencyKey)}&select=id,status,checkout_url,instructions&limit=1`,
          "GET",
        ))?.[0];
        if (existing?.id) {
          return ok({
            paymentId: existing.id,
            checkoutUrl: existing.checkout_url || "",
            instructions: existing.instructions || "",
            status: existing.status || "PENDING",
            reused: true,
          });
        }
      }
      throw err;
    }
    if (!payment?.id) return fail(500, "Paiement impossible.");

    try {
      const phone = String(body.phone || profile.phone || "");
      if (method === "softpay") {
        if (!/^\+226\d{8}$/.test(phone)) {
          await rest(`payments?id=eq.${payment.id}`, "PATCH", { status: "FAILED", error: "Numero burkinabe invalide." });
          return fail(400, "Numero burkinabe invalide.");
        }
        if (!body.network) {
          await rest(`payments?id=eq.${payment.id}`, "PATCH", { status: "FAILED", error: "Reseau manquant." });
          return fail(400, "Choisissez un reseau Mobile Money.");
        }
        const parts = String(profile.name || "Client Go").trim().split(/\s+/);
        const payload: Record<string, unknown> = {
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
          metadata: { paymentId: payment.id, type, source },
        };
        if (body.otp) payload.otp = String(body.otp).trim();
        const result = await saspay(key, "POST", "/payments/softpay/", payload, idempotencyKey || payment.id);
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

      const checkout: Record<string, unknown> = {
        amount: toSaspayAmount(amount),
        currency: "XOF",
        country: "BF",
        description: `Go Depanne ${payment.id}`,
        customer_email: profile.email || `client+${user.id}@godepanne.bf`,
        customer_name: profile.name || "Client Go Depanne",
        metadata: { paymentId: payment.id, type, source },
      };
      if (phone) checkout.customer_phone = phone;
      if (portalOrigin) {
        checkout.return_url = `${portalOrigin}/?paymentId=${payment.id}`;
      } else if (typeof body.returnUrl === "string" && body.returnUrl.startsWith("https://")) {
        checkout.return_url = body.returnUrl;
      }

      const result = await saspay(key, "POST", "/checkout-sessions/", checkout, idempotencyKey || payment.id);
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
      const err = error as Error & { code?: string; status?: number };
      await rest(`payments?id=eq.${payment.id}`, "PATCH", { status: "FAILED", error: err.message });
      if (err.code === "prepayment_otp_missing") {
        return fail(412, "Ce reseau demande un code OTP USSD avant le paiement.", { code: "prepayment_otp_missing" });
      }
      return fail(err.status || 500, err.message || "Paiement impossible.");
    }
  } catch (error) {
    const err = error as Error & { status?: number };
    return fail(err.status || 500, err.message || "Paiement impossible.");
  }
});

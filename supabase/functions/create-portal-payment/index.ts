// Go Dépanne — création d'un paiement depuis l'espace web professionnel.
//
// Lot 4 sépare volontairement deux chemins :
//  * `create-saspay-payment` : intervention et commission, appelées par l'application ;
//    les packs numériques y sont **refusés** (les boutiques interdisent de les vendre
//    hors achat intégré) ;
//  * cette fonction : réservée à l'espace web pro, seule à pouvoir vendre Premium et
//    mise en avant.
//
// Sécurité : la fonction exige une session utilisateur **et** une origine figurant
// dans `PORTAL_ORIGIN` (liste blanche exacte, pas de joker *.vercel.app). Le
// montant n'est jamais celui envoyé par le navigateur : il est relu dans
// `settings` côté serveur.

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function env(name: string): string {
  return Deno.env.get(name) || "";
}

function portalOrigins(): string[] {
  const configured = (env("PORTAL_ORIGIN") || "")
    .split(",")
    .map((value) => value.trim().replace(/\/$/, ""))
    .filter((value) => value.startsWith("https://"));
  return configured.length ? configured : ["https://go-depanne-espace.vercel.app"];
}

function corsFor(origin: string): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Content-Type": "application/json",
    Vary: "Origin",
  };
}

async function rest(path: string, method: string, body?: unknown): Promise<unknown> {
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
    const error = new Error((data as { message?: string })?.message || "Erreur base.") as Error & {
      status?: number;
    };
    error.status = response.status;
    throw error;
  }
  return data;
}

async function requireUser(req: Request): Promise<string> {
  const response = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, {
    headers: {
      Authorization: req.headers.get("Authorization") || "",
      apikey: env("SUPABASE_ANON_KEY") || env("SUPABASE_PUBLISHABLE_KEY"),
    },
  });
  if (!response.ok) {
    const error = new Error("Connectez-vous pour continuer.") as Error & { status?: number };
    error.status = 401;
    throw error;
  }
  const user = (await response.json()) as { id?: string };
  if (!user?.id || !UUID_RE.test(user.id)) {
    const error = new Error("Session invalide.") as Error & { status?: number };
    error.status = 401;
    throw error;
  }
  return user.id;
}

Deno.serve(async (req) => {
  const origin = (req.headers.get("origin") || "").replace(/\/$/, "");
  const allowed = portalOrigins().includes(origin);
  const cors = corsFor(allowed ? origin : portalOrigins()[0]);

  if (req.method === "OPTIONS") {
    return allowed
      ? new Response("ok", { headers: cors })
      : new Response("origine refusee", { status: 403, headers: cors });
  }
  if (req.method !== "POST") return new Response("POST uniquement", { status: 405, headers: cors });
  if (!allowed) {
    return new Response(JSON.stringify({ message: "Origine non autorisee." }), {
      status: 403,
      headers: cors,
    });
  }

  const reply = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: cors });
  const fail = (status: number, message: string) => reply({ message }, status);

  try {
    const uid = await requireUser(req);
    const key = env("SASPAY_API_KEY");
    if (!key) return fail(412, "Cle SasPay absente du serveur.");

    const body = await req.json().catch(() => ({}));
    const type = String(body.type || "");
    if (!["subscription", "boost"].includes(type)) {
      return fail(400, "Type de pack inconnu.");
    }

    const profile = (
      (await rest(`profiles?id=eq.${uid}&select=role,blocked,email,name,phone`, "GET")) as
        | Record<string, unknown>[]
        | null
    )?.[0];
    if (!profile) return fail(412, "Profil incomplet.");
    if (profile.blocked === true) return fail(403, "Compte suspendu.");
    if (profile.role !== "technician") return fail(403, "Reserve aux depanneurs.");

    const tech = (
      (await rest(`technicians?id=eq.${uid}&select=verified`, "GET")) as
        | Record<string, unknown>[]
        | null
    )?.[0];
    if (!tech || tech.verified !== true) {
      return fail(412, "Faites d'abord valider votre dossier KYC avant d'activer un pack.");
    }

    const settings = (
      (await rest("settings?id=eq.monetization&select=*", "GET")) as
        | Record<string, unknown>[]
        | null
    )?.[0] || {};
    if (type === "subscription" && settings.premium_enabled === false) {
      return fail(412, "Le pack Premium est actuellement desactive.");
    }
    if (type === "boost" && settings.boost_enabled === false) {
      return fail(412, "La mise en avant est actuellement desactivee.");
    }

    // Montants fixés par le serveur, jamais par le navigateur.
    const amount =
      type === "subscription"
        ? Math.round(Number(settings.premium_price ?? 5000))
        : Math.round(Number(settings.boost_price ?? 2000));
    const days =
      type === "subscription"
        ? Math.round(Number(settings.premium_days ?? 30))
        : Math.round(Number(settings.boost_days ?? 7));

    const rawIdem = typeof body.idempotencyKey === "string" ? body.idempotencyKey.trim() : "";
    const idempotencyKey = /^[A-Za-z0-9_-]{8,80}$/.test(rawIdem) ? rawIdem : "";

    if (idempotencyKey) {
      const dup = (
        (await rest(
          `payments?uid=eq.${uid}&idempotency_key=eq.${encodeURIComponent(idempotencyKey)}&select=id,status,checkout_url&limit=1`,
          "GET",
        )) as Record<string, unknown>[] | null
      )?.[0];
      if (dup?.status === "SUCCESS") {
        return reply({ paymentId: dup.id, status: "SUCCESS", alreadyPaid: true, reused: true });
      }
      if (dup?.status === "PENDING") {
        return reply({
          paymentId: dup.id,
          checkoutUrl: dup.checkout_url || "",
          status: "PENDING",
          reused: true,
        });
      }
    }

    // Un seul pack en attente par personne et par type.
    const open = (
      (await rest(
        `payments?uid=eq.${uid}&type=eq.${type}&status=eq.PENDING&select=id,checkout_url&limit=1`,
        "GET",
      )) as Record<string, unknown>[] | null
    )?.[0];
    if (open?.id) {
      return reply({
        paymentId: open.id,
        checkoutUrl: open.checkout_url || "",
        status: "PENDING",
        reused: true,
      });
    }

    const payment = (
      (await rest("payments", "POST", {
        uid,
        type,
        mission_id: null,
        amount,
        currency: "XOF",
        days,
        premium_rate: settings.premium_commission_rate ?? 0.03,
        status: "PENDING",
        method: "checkout",
        // Source imposée par le serveur : le déclencheur
        // `payments_digital_source_guard` refuse tout autre valeur.
        source: "web_portal",
        idempotency_key: idempotencyKey || null,
      })) as Record<string, unknown>[] | null
    )?.[0];
    if (!payment?.id) return fail(500, "Paiement impossible.");

    const base = env("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
    const checkout = await fetch(`${base}/checkout-sessions/`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
        Accept: "application/json",
        "Idempotency-Key": idempotencyKey || String(payment.id),
      },
      body: JSON.stringify({
        amount: `${amount}.00`,
        currency: "XOF",
        country: "BF",
        description: `Go Depanne ${payment.id}`,
        customer_email: profile.email || `client+${uid}@godepanne.bf`,
        customer_name: profile.name || "Depanneur Go Depanne",
        metadata: { paymentId: payment.id, type, source: "web_portal" },
        return_url: `${origin}/?paymentId=${payment.id}`,
      }),
    });
    const checkoutJson = await checkout.json().catch(() => ({}));
    const checkoutData = (checkoutJson.data && checkoutJson.success !== false
      ? checkoutJson.data
      : checkoutJson) as Record<string, unknown>;
    if (!checkout.ok || checkoutJson.success === false) {
      await rest(`payments?id=eq.${payment.id}`, "PATCH", {
        status: "FAILED",
        error: String(checkoutData.message || "SasPay a refuse la session.").slice(0, 300),
      }).catch(() => null);
      return fail(502, "SasPay a refuse la creation de la session.");
    }

    await rest(`payments?id=eq.${payment.id}`, "PATCH", {
      saspay_session_id: checkoutData.id || null,
      checkout_url: checkoutData.checkout_url || "",
      provider_status: "PENDING",
    }).catch(() => null);

    return reply({
      paymentId: payment.id,
      checkoutUrl: checkoutData.checkout_url || "",
      amount,
      days,
      status: "PENDING",
    });
  } catch (error) {
    const err = error as Error & { status?: number };
    return fail(err.status || 500, err.message || "Paiement impossible.");
  }
});

// Go Dépanne — écritures d'administration avec exigence de MFA.
//
// Le rôle admin est porté par `app_metadata.role` (écrit uniquement par le
// serveur). Une session admin doit en plus avoir franchi la double
// authentification : `aal = aal2`, c'est-à-dire un facteur TOTP vérifié.
//
// La fonction est le seul chemin d'écriture pour les actions sensibles :
//  * `block` / `unblock`  → `set_user_blocked` (verrou GoTrue + révocation) ;
//  * `grant_admin` / `revoke_admin` → `promote_admin` (service_role seulement) ;
//  * `review_kyc` → `review_kyc_dossier` ;
//  * `settings` → mise à jour des réglages de monétisation ;
//  * `push` → envoi d'une notification push ciblée.
//
// Toute action est journalisée dans `admin_actions` (append-only).

function env(name: string): string {
  return Deno.env.get(name) || "";
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

type Claims = {
  sub?: string;
  role?: string;
  aal?: string;
  app_metadata?: { role?: string };
};

/// Décode la charge utile d'un JWT sans vérifier la signature : la vérification
/// est faite par l'API Auth juste après (`/auth/v1/user`), qui seule fait foi.
function claimsOf(token: string): Claims {
  try {
    const part = token.split(".")[1];
    if (!part) return {};
    return JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/"))) as Claims;
  } catch {
    return {};
  }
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
    const message = (data as { message?: string })?.message || "Erreur base.";
    const error = new Error(message) as Error & { status?: number };
    error.status = response.status;
    throw error;
  }
  return data;
}

async function rpc(name: string, args: Record<string, unknown>): Promise<unknown> {
  return rest(`rpc/${name}`, "POST", args);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ message: "POST uniquement." }, 405);

  const raw = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  if (!raw) return json({ message: "Connectez-vous pour continuer." }, 401);

  // 1. Jeton réellement valide ?
  const auth = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, {
    headers: { Authorization: `Bearer ${raw}`, apikey: env("SUPABASE_ANON_KEY") },
  });
  if (!auth.ok) return json({ message: "Session invalide." }, 401);
  const user = (await auth.json()) as { id?: string };
  const claims = claimsOf(raw);

  // 2. Administrateur, non bloqué ?
  const profiles = (await rest(
    `profiles?id=eq.${user.id}&select=role,blocked`,
    "GET",
  )) as { role?: string; blocked?: boolean }[] | null;
  const profile = profiles?.[0];
  const isAdmin = claims.app_metadata?.role === "admin" || profile?.role === "admin";
  if (!isAdmin || profile?.blocked === true) {
    return json({ message: "Réservé à l'administration." }, 403);
  }

  // 3. Double authentification obligatoire.
  //    `aal2` est posé par Supabase après vérification d'un facteur TOTP.
  if (claims.aal !== "aal2") {
    return json(
      {
        message: "Double authentification requise pour cette action.",
        code: "mfa_required",
      },
      403,
    );
  }

  const body = await req.json().catch(() => ({}));
  const action = String(body.action || "");
  const target = body.uid ? String(body.uid) : null;

  try {
    switch (action) {
      case "block":
      case "unblock": {
        if (!target) return json({ message: "Compte manquant." }, 400);
        await rpc("set_user_blocked", { p_uid: target, p_blocked: action === "block" });
        return json({ ok: true });
      }
      case "grant_admin":
      case "revoke_admin": {
        if (!target) return json({ message: "Compte manquant." }, 400);
        await rpc("promote_admin", { p_uid: target, p_enabled: action === "grant_admin" });
        return json({ ok: true });
      }
      case "review_kyc": {
        const approved = body.approved === true;
        await rpc("review_kyc_dossier", {
          p_technician_id: target,
          p_approved: approved,
          p_reason: typeof body.reason === "string" ? body.reason.slice(0, 500) : null,
        });
        return json({ ok: true });
      }
      case "settings": {
        const allowed = [
          "commission_rate",
          "premium_commission_rate",
          "premium_price",
          "boost_price",
          "boost_days",
          "premium_days",
          "debt_limit",
          "premium_enabled",
          "boost_enabled",
          "allow_partial_commission_settlement",
        ];
        const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
        for (const key of allowed) {
          if (body[key] !== undefined && body[key] !== null) patch[key] = body[key];
        }
        if (Object.keys(patch).length <= 1) return json({ message: "Aucun réglage." }, 400);
        await rest("settings?id=eq.monetization", "PATCH", patch);
        // Le journal est écrit par le déclencheur `settings_journal`.
        return json({ ok: true });
      }
      case "push": {
        if (!target) return json({ message: "Destinataire manquant." }, 400);
        const title = String(body.title || "").slice(0, 120);
        const text = String(body.body || "").slice(0, 240);
        if (!title || !text) return json({ message: "Titre et texte requis." }, 400);
        // Journalisé d'abord : la notification part par la file `push_outbox`.
        const inserted = (await rest("notifications", "POST", {
          user_id: target,
          title,
          body: text,
          mission_id: body.missionId ?? null,
        })) as unknown;
        return json({ ok: true, notification: Array.isArray(inserted) ? inserted[0] : null });
      }
      default:
        return json({ message: "Action inconnue." }, 400);
    }
  } catch (error) {
    const err = error as Error & { status?: number };
    return json({ message: err.message || "Action impossible." }, err.status && err.status < 500 ? 400 : 500);
  }
});

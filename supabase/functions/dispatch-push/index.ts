// Go Dépanne — distribution des notifications push (Firebase Cloud Messaging v1).
//
// Deux modes d'appel, même fonction :
//
//  1. **Dépileur (cron)** — sans corps de requête, ou `{ "mode": "drain" }` :
//     réserve un lot dans `push_outbox` (RPC `claim_push_batch`, verrou
//     `FOR UPDATE SKIP LOCKED`), envoie, puis referme le lot
//     (`close_push_batch`) avec nouvelle tentative programmée en cas d'échec.
//     Aucun webhook à configurer à la main, et deux exécutions simultanées ne
//     peuvent pas envoyer deux fois la même notification.
//
//  2. **Envoi direct** — `{ user_id, title, body, mission_id }` (ou l'objet
//     `record` d'un webhook Supabase). Utilisé par l'administration.
//
// Corrigé par rapport à la version précédente : envoi Android **et** iOS,
// suppression des jetons morts (`invalid_at`), journal `push_attempts`, alerte
// `ops_alerts` au-delà de 50 % d'échecs, canal Android « missions », priorité
// haute, et aucune donnée sensible dans la charge utile.

import { createClient } from "jsr:@supabase/supabase-js@2";

type DeviceToken = {
  token: string;
  /**
   * Nature de la valeur stockée : `fid` (Firebase Installation ID, ce
   * qu'enregistre l'application depuis firebase_messaging 17) ou
   * `registration_token` (anciennes installations Android/iOS). La colonne
   * `device_tokens.token_kind` porte cette information ; `null` = ancienne
   * ligne, traitée comme un jeton d'enregistrement pour continuer à livrer.
   */
  token_kind: "fid" | "registration_token" | null;
  platform: "android" | "ios" | null;
  device_model: string | null;
};

type SendOutcome = "sent" | "drop" | "retry" | "failed";

type OutboxRow = {
  outbox_id: string;
  notification_id: string;
  user_id: string;
  mission_id: string | null;
  title: string;
  body: string;
};

type Payload = {
  title: string;
  body: string;
  missionId: string | null;
  notificationId: string | null;
};

const ALERT_THRESHOLD = 0.5;
const BATCH_SIZE = 100;
const MAX_ROUNDS = 5;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ message: "POST uniquement." }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceKey) {
    return json({ message: "Configuration serveur incomplète." }, 500);
  }
  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  if (!(await isTrustedCaller(req, admin))) {
    return json({ message: "Réservé au serveur." }, 401);
  }

  const body = await req.json().catch(() => ({}));
  const record = body.record ?? body;

  // Mode envoi direct quand un destinataire est fourni explicitement.
  if (record.user_id) {
    return await sendDirect(admin, record);
  }
  return await drain(admin);
});

// ---------------------------------------------------------------------------
// Mode 1 : dépileur
// ---------------------------------------------------------------------------
async function drain(admin: ReturnType<typeof createClient>): Promise<Response> {
  const projectId = await projectIdOrNull(admin);
  if (!projectId) {
    return json({
      message: "FCM_SERVICE_ACCOUNT_JSON absent : aucun envoi.",
      sent: 0,
      processed: 0,
    }, 412);
  }

  let sent = 0;
  let failed = 0;
  let dropped = 0;
  let processed = 0;

  for (let round = 0; round < MAX_ROUNDS; round++) {
    const { data: batch, error } = await admin.rpc("claim_push_batch", {
      p_limit: BATCH_SIZE,
    });
    if (error) {
      await alert(admin, `claim_push_batch : ${error.message}`);
      return json({ message: "File d'envoi illisible." }, 500);
    }
    const rows = (batch ?? []) as OutboxRow[];
    if (rows.length === 0) break;

    const done: string[] = [];
    const retry: string[] = [];
    let roundError: string | null = null;

    for (const row of rows) {
      processed += 1;
      const payload: Payload = {
        title: String(row.title ?? "Go Dépanne").slice(0, 120),
        body: String(row.body ?? "").slice(0, 240),
        missionId: isUuid(row.mission_id) ? row.mission_id : null,
        notificationId: row.notification_id,
      };
      const result = await deliver(admin, row.user_id, payload);
      sent += result.sent;
      failed += result.failed;
      dropped += result.dropped;
      if (result.failed > 0) {
        retry.push(row.outbox_id);
        roundError = "au moins un appareil en échec";
      } else {
        done.push(row.outbox_id);
      }
    }

    if (done.length) {
      await admin.rpc("close_push_batch", { p_outbox_ids: done, p_error: null });
    }
    if (retry.length) {
      await admin.rpc("close_push_batch", {
        p_outbox_ids: retry,
        p_error: roundError ?? "échec d'envoi",
      });
    }
  }

  if (failed > 0 && failed / Math.max(processed, 1) >= ALERT_THRESHOLD) {
    await alert(admin, `Lot push : ${failed} échec(s) sur ${processed} appareil(s).`);
  }

  return json({ processed, sent, failed, dropped });
}

// ---------------------------------------------------------------------------
// Mode 2 : envoi direct à un utilisateur
// ---------------------------------------------------------------------------
async function sendDirect(
  admin: ReturnType<typeof createClient>,
  record: Record<string, unknown>,
): Promise<Response> {
  const userId = String(record.user_id ?? "");
  if (!isUuid(userId)) return json({ message: "Destinataire manquant." }, 400);
  if (!(await projectIdOrNull(admin))) {
    return json({
      message: "FCM_SERVICE_ACCOUNT_JSON absent : aucune notification envoyée.",
      sent: 0,
      removed: 0,
    }, 412);
  }

  const payload: Payload = {
    title: String(record.title ?? "Go Dépanne").slice(0, 120),
    body: String(record.body ?? "").slice(0, 240),
    missionId: isUuid(record.mission_id) ? String(record.mission_id) : null,
    notificationId: isUuid(record.id) ? String(record.id) : null,
  };
  const result = await deliver(admin, userId, payload);
  return json(result);
}

// ---------------------------------------------------------------------------
// Envoi vers tous les appareils actifs d'un utilisateur
// ---------------------------------------------------------------------------
async function deliver(
  admin: ReturnType<typeof createClient>,
  userId: string,
  payload: Payload,
): Promise<{ sent: number; failed: number; dropped: number; skipped: string | null }> {
  const { data: tokens, error } = await admin
    .from("device_tokens")
    .select("token,token_kind,platform,device_model")
    .eq("user_id", userId)
    .is("invalid_at", null);

  if (error) {
    await logAttempt(admin, userId, payload.missionId, null, "failed", error.message, null);
    return { sent: 0, failed: 1, dropped: 0, skipped: "tokens" };
  }
  if (!tokens || tokens.length === 0) {
    return { sent: 0, failed: 0, dropped: 0, skipped: "aucun appareil" };
  }

  const projectId = await projectIdOrNull(admin);
  if (!projectId) return { sent: 0, failed: 1, dropped: 0, skipped: "fcm" };

  const accessToken = await fcmAccessToken();
  let sent = 0;
  let failed = 0;
  let dropped = 0;

  for (const device of tokens as DeviceToken[]) {
    const outcome = await sendToDevice(projectId, accessToken, device, payload);
    if (outcome === "sent") sent += 1;
    if (outcome === "failed" || outcome === "retry") failed += 1;
    if (outcome === "drop") {
      dropped += 1;
      // Le jeton n'est plus valide : on l'invalide sans le supprimer pour garder
      // la trace (et pour qu'un même appareil qui se réenregistre reparte propre).
      await admin
        .from("device_tokens")
        .update({ invalid_at: new Date().toISOString() })
        .eq("token", device.token);
    }
    await logAttempt(admin, userId, payload.missionId, device.token, outcome, null, device.platform);
  }
  return { sent, failed, dropped, skipped: null };
}

async function projectIdOrNull(admin: ReturnType<typeof createClient>): Promise<string | null> {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON") ?? "";
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    return parsed.project_id ?? null;
  } catch (error) {
    await alert(admin, `FCM_SERVICE_ACCOUNT_JSON illisible : ${error}`);
    return null;
  }
}

async function sendToDevice(
  projectId: string,
  accessToken: string,
  device: DeviceToken,
  payload: Payload,
): Promise<SendOutcome> {
  const data: Record<string, string> = {};
  if (payload.missionId) data.missionId = payload.missionId;
  if (payload.notificationId) data.notificationId = payload.notificationId;

  // Cible FCM : `fid` pour une installation enregistrée par
  // firebase_messaging 17+, `token` pour une ancienne installation. Les deux
  // champs ne sont jamais envoyés ensemble (refus de l'API).
  const target =
    device.token_kind === "fid"
      ? { fid: device.token }
      : { token: device.token };

  const message = {
    ...target,
    notification: { title: payload.title, body: payload.body },
    data,
    android: {
      priority: "HIGH",
      // "missions" : canal créé par MainActivity, déclaré dans le manifeste.
      notification: { channel_id: "missions", sound: "default" },
    },
    apns: {
      headers: { "apns-priority": "10", "apns-push-type": "alert" },
      payload: {
        aps: {
          alert: { title: payload.title, body: payload.body },
          sound: "default",
          "content-available": 1,
          "mutable-content": 1,
        },
      },
    },
  };

  let response: Response;
  try {
    response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(projectId)}/messages:send`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({ message }),
      },
    );
  } catch (error) {
    console.error("FCM réseau", error);
    return "retry";
  }

  if (response.ok) return "sent";

  const detail = await response.json().catch(() => ({}));
  const first = detail?.error?.details?.[0] ?? {};
  const code = first.errorCode ?? detail?.error?.status ?? "";
  const description = JSON.stringify(first).toLowerCase();

  if (
    response.status === 404 ||
    code === "UNREGISTERED" ||
    code === "INVALID_ARGUMENT" ||
    description.includes("not a valid fcm registration token") ||
    description.includes("requested entity was not found")
  ) {
    return "drop";
  }
  if (response.status === 429 || response.status >= 500) return "retry";

  console.error("FCM refusé", response.status, JSON.stringify(detail).slice(0, 400));
  return "failed";
}

async function logAttempt(
  admin: ReturnType<typeof createClient>,
  userId: string,
  missionId: string | null,
  token: string | null,
  outcome: SendOutcome,
  error: string | null,
  platform: string | null,
) {
  // Jamais le jeton complet dans le journal : seulement sa fin.
  const suffix = token ? `…${token.slice(-6)}` : null;
  const { error: insertError } = await admin.from("push_attempts").insert({
    user_id: userId,
    mission_id: missionId,
    token_suffix: suffix,
    platform,
    outcome,
    error: error?.slice(0, 300) ?? null,
  });
  if (insertError) console.error("journal push", insertError.message);
}

async function alert(admin: ReturnType<typeof createClient>, message: string) {
  console.error("ALERTE", message);
  try {
    await admin
      .from("ops_alerts")
      .insert({ source: "dispatch-push", message: message.slice(0, 500) });
  } catch (error) {
    console.error("ops_alerts", error);
  }
  const url = Deno.env.get("ALERT_WEBHOOK_URL") ?? "";
  if (!url) return;
  try {
    await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ text: `[Go Dépanne] ${message}` }),
    });
  } catch (error) {
    console.error("alerte non envoyée", error);
  }
}

/// Appelant autorisé : service_role (cron/webhook), secret partagé, ou admin.
async function isTrustedCaller(
  req: Request,
  admin: ReturnType<typeof createClient>,
): Promise<boolean> {
  const expected = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";
  if (expected && (req.headers.get("x-push-secret") ?? "") === expected) return true;

  const raw = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!raw) return false;
  const part = raw.split(".")[1];
  if (part) {
    try {
      const payload = JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/")));
      if (payload.role === "service_role") return true;
    } catch {
      // Jeton opaque (clé publishable) : vérification par l'API Auth.
    }
  }
  const { data } = await admin.auth.getUser(raw);
  if (!data.user) return false;
  const { data: profile } = await admin
    .from("profiles")
    .select("role, blocked")
    .eq("id", data.user.id)
    .maybeSingle();
  return profile?.role === "admin" && profile?.blocked !== true;
}

function isUuid(value: unknown): boolean {
  return typeof value === "string" && /^[0-9a-f-]{36}$/i.test(value);
}

async function fcmAccessToken(): Promise<string> {
  const account = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT_JSON") ?? "{}");
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = b64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signed = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claim}`)),
  );
  const assertion = `${header}.${claim}.${b64urlBytes(signed)}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const payload = await response.json();
  if (!response.ok || !payload.access_token) throw new Error("Jeton FCM refusé.");
  return payload.access_token as string;
}

function pemToDer(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function b64url(text: string): string {
  return b64urlBytes(new TextEncoder().encode(text));
}

function b64urlBytes(bytes: Uint8Array): string {
  let text = "";
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

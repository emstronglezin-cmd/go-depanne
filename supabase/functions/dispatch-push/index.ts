Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST uniquement", { status: 405 });
  if (!isService(req)) {
    return Response.json({ message: "Réservé au serveur." }, { status: 401 });
  }
  const body = await req.json().catch(() => ({}));
  const userId = String(body.user_id || "");
  if (!/^[0-9a-f-]{36}$/i.test(userId)) {
    return Response.json({ message: "Destinataire manquant." }, { status: 400 });
  }
  const fcmAccount = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON") || "";
  if (!fcmAccount) {
    return Response.json({
      message: "Secret FCM_SERVICE_ACCOUNT_JSON absent. Aucune notification n'a été envoyée.",
      sent: 0,
    }, { status: 412 });
  }
  const tokens = await rest(`device_tokens?user_id=eq.${userId}&select=token,platform`);
  let sent = 0;
  let removed = 0;
  if (fcmAccount) {
    const account = JSON.parse(fcmAccount);
    const access = await fcmAccessToken(account);
    for (const row of tokens.filter((item) => item.platform === "android")) {
      const result = await sendFcm(account.project_id, access, row.token, body);
      if (result === "sent") sent += 1;
      if (result === "drop") {
        await dropToken(row.token);
        removed += 1;
      }
    }
  }
  return Response.json({ sent, removed });
});

function isService(req) {
  const raw = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const part = raw.split(".")[1];
  if (!part) return false;
  try {
    const json = JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/")));
    return json.role === "service_role";
  } catch {
    return false;
  }
}

async function rest(path, method = "GET", body) {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  const response = await fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
      Prefer: "return=minimal",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (method === "GET") return response.ok ? response.json() : [];
  return response.ok;
}

async function dropToken(token) {
  await rest(`device_tokens?token=eq.${encodeURIComponent(token)}`, "DELETE");
}

async function sendFcm(projectId, accessToken, token, notice) {
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      message: {
        token,
        notification: {
          title: String(notice.title || "Go Dépanne").slice(0, 120),
          body: String(notice.body || "").slice(0, 240),
        },
        data: notice.mission_id ? { missionId: String(notice.mission_id) } : {},
      },
    }),
  });
  if (response.ok) return "sent";
  const error = await response.json().catch(() => ({}));
  const code = error.error?.details?.[0]?.errorCode || error.error?.status || "";
  if (response.status === 404 || code === "UNREGISTERED") return "drop";
  return "failed";
}

async function fcmAccessToken(account) {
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
  const signed = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(`${header}.${claim}`),
  ));
  const assertion = `${header}.${claim}.${b64urlBytes(signed)}`;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const json = await response.json();
  if (!response.ok || !json.access_token) throw new Error("Jeton FCM refusé.");
  return json.access_token;
}

function pemToDer(pem) {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----/, "").replace(/-----END PRIVATE KEY-----/, "").replace(/\s/g, "");
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function b64url(text) {
  return b64urlBytes(new TextEncoder().encode(text));
}

function b64urlBytes(bytes) {
  let text = "";
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

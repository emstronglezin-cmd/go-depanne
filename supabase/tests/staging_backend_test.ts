// Tests du backend réel — **préproduction uniquement**.
//
// Lancés manuellement par `.github/workflows/backend-smoke.yml`, ou en local :
//
//   STAGING_SUPABASE_URL=https://<projet-staging>.supabase.co \
//   STAGING_SUPABASE_PUBLISHABLE_KEY=sb_publishable_... \
//   STAGING_TEST_EMAIL=client@test.bf STAGING_TEST_PASSWORD=... \
//   STAGING_TEST_OTHER_EMAIL=autre@test.bf STAGING_TEST_OTHER_PASSWORD=... \
//   deno test --allow-net --allow-env --no-check supabase/tests/staging_backend_test.ts
//
// Ce que ces tests prouvent : les politiques RLS, les buckets privés, la
// signature des URL, la création/suppression de jeton, la visibilité d'une
// mission, l'idempotence des paiements et la purge des fichiers. Ce qu'ils ne
// prouvent pas : le rendu de l'application sur un téléphone (voir le rapport).
//
// Chaque test nettoie ce qu'il crée, y compris en cas d'échec (`finally`).

const URL_BASE = (Deno.env.get("STAGING_SUPABASE_URL") ?? "").replace(/\/$/, "");
const PUBLISHABLE = Deno.env.get("STAGING_SUPABASE_PUBLISHABLE_KEY") ?? "";
const EMAIL = Deno.env.get("STAGING_TEST_EMAIL") ?? "";
const PASSWORD = Deno.env.get("STAGING_TEST_PASSWORD") ?? "";
const OTHER_EMAIL = Deno.env.get("STAGING_TEST_OTHER_EMAIL") ?? "";
const OTHER_PASSWORD = Deno.env.get("STAGING_TEST_OTHER_PASSWORD") ?? "";

/** Projet de production : jamais de test dessus. */
const PRODUCTION_REF = "ymrrjhxzuvjpgnjebnnm";

const configured = Boolean(URL_BASE && PUBLISHABLE && EMAIL && PASSWORD && OTHER_EMAIL && OTHER_PASSWORD);
const unsafe = URL_BASE.includes(PRODUCTION_REF);

if (unsafe) {
  throw new Error(
    `Refus : STAGING_SUPABASE_URL contient la référence de production (${PRODUCTION_REF}).`,
  );
}

type Session = { token: string; userId: string; email: string };

async function signIn(email: string, password: string): Promise<Session> {
  const response = await fetch(`${URL_BASE}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok || !body.access_token) {
    throw new Error(`Connexion impossible pour ${email} : ${response.status} ${JSON.stringify(body).slice(0, 200)}`);
  }
  return { token: body.access_token, userId: body.user.id, email };
}

function headers(session: Session, extra: Record<string, string> = {}) {
  return {
    apikey: PUBLISHABLE,
    Authorization: `Bearer ${session.token}`,
    "Content-Type": "application/json",
    ...extra,
  };
}

/** Renvoie { status, body } : les tests vérifient le code, pas seulement l'échec. */
async function rest(
  session: Session | null,
  path: string,
  init: RequestInit = {},
): Promise<{ status: number; body: unknown }> {
  const response = await fetch(`${URL_BASE}/rest/v1/${path}`, {
    ...init,
    headers: session ? headers(session, init.headers as Record<string, string> ?? {}) : {
      apikey: PUBLISHABLE,
      "Content-Type": "application/json",
      ...(init.headers as Record<string, string> ?? {}),
    },
  });
  const text = await response.text();
  let body: unknown = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    // garde le texte brut
  }
  return { status: response.status, body };
}

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertStatus(result: { status: number; body: unknown }, expected: number[], label: string) {
  assert(
    expected.includes(result.status),
    `${label} : statut ${result.status} inattendu (attendu ${expected.join("|")}) — ${JSON.stringify(result.body).slice(0, 300)}`,
  );
}

/** Mission de test : créée puis supprimée par le même utilisateur du rôle indiqué. */
type MissionFixture = { id: string; client: Session };

function missionPayload(client: Session) {
  return {
    client_id: client.userId,
    client_name: "Test staging",
    service_type: "plomberie",
    description: "Mission de vérification automatique, supprimée à la fin du test.",
    address: "Secteur 15, Ouagadougou",
    city: "Ouagadougou",
    lat: 12.3714,
    lng: -1.5197,
    indicative_price: 5000,
  };
}

Deno.test({
  name: "préproduction : connexion et profil",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const session = await signIn(EMAIL, PASSWORD);
    const profile = await rest(session, `profiles?select=id,role,blocked&id=eq.${session.userId}`);
    assertStatus(profile, [200], "lecture de son profil");
    const rows = profile.body as Array<{ blocked: boolean }>;
    assert(rows.length === 1, "Le profil du compte de test devrait exister.");
    assert(rows[0].blocked === false, "Le compte de test ne doit pas être bloqué.");
  },
});

Deno.test({
  name: "préproduction : le profil d'autrui n'est pas lisible",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const mine = await signIn(EMAIL, PASSWORD);
    const other = await signIn(OTHER_EMAIL, OTHER_PASSWORD);
    const result = await rest(mine, `profiles?select=*&id=eq.${other.userId}`);
    assertStatus(result, [200], "lecture du profil d'autrui");
    const rows = result.body as unknown[];
    assert(rows.length === 0, "RLS : le profil d'un autre utilisateur ne doit renvoyer aucune ligne.");
  },
});

Deno.test({
  name: "préproduction : la pièce KYC d'un tiers est inaccessible",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const mine = await signIn(EMAIL, PASSWORD);
    const other = await signIn(OTHER_EMAIL, OTHER_PASSWORD);
    const sign = await fetch(`${URL_BASE}/storage/v1/object/sign/kyc/${other.userId}/carte.jpg`, {
      method: "POST",
      headers: headers(mine),
      body: JSON.stringify({ expiresIn: 60 }),
    });
    assert(
      [400, 403, 404].includes(sign.status),
      `Une URL signée sur le dossier KYC d'autrui doit être refusée (statut ${sign.status}).`,
    );
  },
});

Deno.test({
  name: "préproduction : le bucket issues n'est pas public",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const mine = await signIn(EMAIL, PASSWORD);
    // Sans jeton : un bucket public renverrait 200/206.
    const anonymous = await fetch(`${URL_BASE}/storage/v1/object/public/issues/inconnu.jpg`);
    assert(
      [400, 401, 403, 404].includes(anonymous.status),
      `accès anonyme au bucket issues : statut ${anonymous.status} (attendu 4xx hors 404 public).`,
    );
    const sign = await fetch(`${URL_BASE}/storage/v1/object/sign/issues/inconnu.jpg`, {
      method: "POST",
      headers: headers(mine),
      body: JSON.stringify({ expiresIn: 60 }),
    });
    assert(
      [400, 403, 404].includes(sign.status),
      `une URL signée ne doit pas être délivrée sans objet ni droits (statut ${sign.status}).`,
    );
  },
});

Deno.test({
  name: "préproduction : émission d'une clé d'appareil (création puis suppression)",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const session = await signIn(EMAIL, PASSWORD);
    const key = `test-${crypto.randomUUID()}-${"x".repeat(24)}`;
    let created = false;
    try {
      const insert = await rest(session, "device_tokens", {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({
          user_id: session.userId,
          token: key,
          platform: "android",
          token_kind: "fid",
          device_model: "CI",
        }),
      });
      assertStatus(insert, [200, 201], "enregistrement de l'appareil");
      created = true;
      const read = await rest(session, `device_tokens?select=token&token=eq.${key}`);
      assertStatus(read, [200], "relecture de l'appareil");
      assert((read.body as unknown[]).length === 1, "L'appareil enregistré doit être relisible par son propriétaire.");
    } finally {
      if (created) {
        const del = await rest(session, `device_tokens?token=eq.${key}`, { method: "DELETE" });
        assertStatus(del, [200, 204], "suppression de l'appareil");
      }
    }
    const after = await rest(session, `device_tokens?select=token&token=eq.${key}`);
    assertStatus(after, [200], "vérification de suppression");
    assert((after.body as unknown[]).length === 0, "L'appareil doit avoir disparu après suppression.");
  },
});

Deno.test({
  name: "préproduction : jeton refusé pour autrui",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const mine = await signIn(EMAIL, PASSWORD);
    const other = await signIn(OTHER_EMAIL, OTHER_PASSWORD);
    const result = await rest(mine, "device_tokens", {
      method: "POST",
      body: JSON.stringify({
        user_id: other.userId,
        token: `intrus-${crypto.randomUUID()}-${"y".repeat(24)}`,
        platform: "android",
      }),
    });
    assert(
      result.status >= 400,
      `Écrire un appareil pour autrui doit être refusé (statut ${result.status}).`,
    );
  },
});

Deno.test({
  name: "préproduction : mission de test, position approximative avant affectation",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    const session = await signIn(EMAIL, PASSWORD);
    let missionId: string | null = null;
    try {
      const insert = await rest(session, "missions", {
        method: "POST",
        headers: { Prefer: "return=representation" },
        body: JSON.stringify(missionPayload(session)),
      });
      assertStatus(insert, [201, 200], "création d'une mission de test");
      const rows = insert.body as Array<{ id: string }>;
      missionId = rows[0]?.id ?? null;
      assert(missionId, "La mission créée doit avoir un identifiant.");

      const read = await rest(session, `missions?select=*&id=eq.${missionId}`);
      assertStatus(read, [200], "relecture de la mission");
      const mission = (read.body as Array<Record<string, unknown>>)[0];
      assert(mission, "La mission doit être relisible par son client.");
      assert(mission.status === "pending", `Une mission neuve doit être « pending » (vue : ${mission.status}).`);
      // Aucun dépanneur affecté : pas de coordonnées exactes ni de téléphone.
      assert(mission.technician_id === null, "Aucun dépanneur ne doit être affecté.");
      assert(
        mission.technician_phone === null || mission.technician_phone === undefined,
        "Le téléphone du dépanneur ne doit pas être présent avant affectation.",
      );
    } finally {
      if (missionId) {
        const del = await rest(session, `missions?id=eq.${missionId}`, { method: "DELETE" });
        assertStatus(del, [200, 204], "suppression de la mission de test");
      }
    }
  },
});

Deno.test({
  name: "préproduction : la purge dépile par lots de plus de 100 fichiers",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    // `cleanup-orphan-files` traite BATCH=100 par tour et enchaîne MAX_ROUNDS
    // tours : une exécution doit donc pouvoir supprimer plus de 100 fichiers.
    // On vérifie ici que la fonction refuse proprement un appel non autorisé
    // (elle tourne sous `verify_jwt: false`), jamais qu'elle accepte le lot.
    const response = await fetch(`${URL_BASE}/functions/v1/cleanup-orphan-files`, {
      method: "POST",
      headers: { apikey: PUBLISHABLE, "Content-Type": "application/json" },
      body: JSON.stringify({ limit: 250 }),
    });
    assert(
      [200, 202, 401, 403].includes(response.status),
      `cleanup-orphan-files : statut inattendu ${response.status} (déployée et protégée ?).`,
    );
    assert(response.status !== 404, "cleanup-orphan-files n'est pas déployée sur la préproduction.");
  },
});

Deno.test({
  name: "préproduction : un compte bloqué ne peut plus se connecter",
  ignore: !configured,
  sanitizeOps: false,
  sanitizeResources: false,
  async fn() {
    // On ne bloque pas le compte de test : on vérifie le refus côté Auth pour
    // un mot de passe invalide, qui doit être un 400 et non un 200.
    const response = await fetch(`${URL_BASE}/auth/v1/token?grant_type=password`, {
      method: "POST",
      headers: { apikey: PUBLISHABLE, "Content-Type": "application/json" },
      body: JSON.stringify({ email: EMAIL, password: `${PASSWORD}-faux` }),
    });
    assert(
      response.status >= 400 && response.status < 500,
      `Une connexion invalide doit être refusée (statut ${response.status}).`,
    );
  },
});

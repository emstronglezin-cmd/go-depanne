// Go Dépanne — rapport de santé et alertes d'exploitation.
//
// Appelée par un cron (externe ou pg_cron). Elle rassemble les signaux qui
// comptent et n'alerte **que** lorsqu'il y a quelque chose à faire :
//
//  * push en échec ou file `push_outbox` bloquée ;
//  * événements SasPay en échec (paiements réconciliés à la main) ;
//  * paiements confirmés sans montant vérifié (doit rester à 0) ;
//  * comptes en attente de vérification KYC depuis trop longtemps ;
//  * `ops_alerts` non acquittées.
//
// Secret : `x-health-secret` doit correspondre à `HEALTH_REPORT_SECRET` (ou à
// l'en-tête d'autorisation service_role). Sans secret configuré, la fonction
// refuse de répondre : elle ne doit pas être publique.

type Check = {
  name: string;
  ok: boolean;
  count: number;
  detail?: string;
  severity: "info" | "warning" | "critical";
};

function env(name: string): string {
  return Deno.env.get(name) || "";
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

async function rest(path: string): Promise<unknown> {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/${path}`, {
    headers: {
      apikey: env("SUPABASE_SERVICE_ROLE_KEY"),
      Authorization: `Bearer ${env("SUPABASE_SERVICE_ROLE_KEY")}`,
      Accept: "application/json",
      Prefer: "count=exact",
    },
  });
  const text = await response.text();
  if (!response.ok) throw new Error(text.slice(0, 200) || "Erreur base.");
  return text ? JSON.parse(text) : [];
}

async function count(path: string): Promise<number> {
  const rows = (await rest(path)) as unknown;
  return Array.isArray(rows) ? rows.length : 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST" && req.method !== "GET") {
    return json({ message: "GET ou POST uniquement." }, 405);
  }

  const expected = env("HEALTH_REPORT_SECRET");
  const given = req.headers.get("x-health-secret") || "";
  const service = req.headers.get("Authorization") || "";
  if (!expected || (given !== expected && !service.includes(env("SUPABASE_SERVICE_ROLE_KEY")))) {
    // Pas de secret configuré = pas de rapport : on ne divulgue pas l'état interne.
    return json({ message: "Réservé à l'exploitation." }, 403);
  }

  const checks: Check[] = [];

  try {
    const pushFailures = await count(
      "push_attempts?select=id&outcome=in.(failed,retry)&created_at=gt." +
        new Date(Date.now() - 3600_000).toISOString(),
    );
    checks.push({
      name: "push_attempts_failed_1h",
      ok: pushFailures < 10,
      count: pushFailures,
      severity: pushFailures < 10 ? "info" : "warning",
      detail: "Échecs d'envoi push sur la dernière heure.",
    });

    const stuck = await count(
      "push_outbox?select=id&processed_at=is.null&attempt_count=gte.5",
    );
    checks.push({
      name: "push_outbox_bloquee",
      ok: stuck === 0,
      count: stuck,
      severity: stuck === 0 ? "info" : "critical",
      detail: "Notifications abandonnées après 5 tentatives.",
    });

    const saspayErrors = await count(
      "saspay_events?select=id&status=in.(failed,ignored)&received_at=gt." +
        new Date(Date.now() - 86_400_000).toISOString(),
    );
    checks.push({
      name: "saspay_events_failed_24h",
      ok: saspayErrors === 0,
      count: saspayErrors,
      severity: saspayErrors === 0 ? "info" : saspayErrors < 5 ? "warning" : "critical",
      detail: "Événements SasPay non appliqués sur 24 h.",
    });

    const unverified = await count(
      "payments?select=id&status=eq.SUCCESS&provider_amount=is.null",
    );
    checks.push({
      name: "paiements_sans_montant_verifie",
      ok: unverified === 0,
      count: unverified,
      severity: unverified === 0 ? "info" : "critical",
      detail: "Paiements confirmés sans montant vérifié côté SasPay.",
    });

    const staleKyc = await count(
      "technicians?select=id&verification_status=eq.pending&updated_at=lt." +
        new Date(Date.now() - 3 * 86_400_000).toISOString(),
    );
    checks.push({
      name: "kyc_en_attente_3j",
      ok: staleKyc < 20,
      count: staleKyc,
      severity: staleKyc < 20 ? "info" : "warning",
      detail: "Dossiers KYC en attente depuis plus de 3 jours.",
    });

    const alerts = await count("ops_alerts?select=id&acknowledged_at=is.null");
    checks.push({
      name: "ops_alerts_non_acquittees",
      ok: alerts === 0,
      count: alerts,
      severity: alerts === 0 ? "info" : "warning",
      detail: "Alertes d'exploitation non acquittées.",
    });
  } catch (error) {
    return json({ message: `Rapport impossible : ${error}` }, 500);
  }

  const problems = checks.filter((check) => !check.ok);
  const worst = problems.some((check) => check.severity === "critical")
    ? "critical"
    : problems.length
      ? "warning"
      : "ok";

  // Notification d'exploitation : une ligne par rapport en anomalie.
  if (problems.length) {
    await fetch(`${env("SUPABASE_URL")}/rest/v1/ops_alerts`, {
      method: "POST",
      headers: {
        apikey: env("SUPABASE_SERVICE_ROLE_KEY"),
        Authorization: `Bearer ${env("SUPABASE_SERVICE_ROLE_KEY")}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        source: "health-report",
        message: problems
          .map((check) => `${check.name}=${check.count}`)
          .join(", ")
          .slice(0, 500),
      }),
    }).catch(() => null);
  }

  const webhook = env("ALERT_WEBHOOK_URL");
  if (webhook && worst !== "ok") {
    await fetch(webhook, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        text:
          `[Go Dépanne] santé ${worst} : ` +
          problems.map((check) => `${check.name}=${check.count}`).join(", "),
      }),
    }).catch(() => null);
  }

  return json({ status: worst, checked_at: new Date().toISOString(), checks });
});

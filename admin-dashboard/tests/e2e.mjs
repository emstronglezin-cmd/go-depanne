#!/usr/bin/env node
/**
 * Go Dépanne — tests de bout en bout (PHASE 7, partiel) contre le backend réel.
 *
 * Parcours réellement exécuté :
 *   client (JWT) → création de mission → clarification du prix par le
 *   technicien (respond_to_mission) → progression du statut
 *   (update_mission_status) → déclaration d'un paiement en espèces
 *   (declare_cash_payment) → calcul de commission (commission_of) →
 *   écritures financial_ledger → lecture par le tableau de bord
 *   (admin_dashboard_stats / mission_events / admin_payment_detail).
 *
 * Le parcours SasPay n'est PAS simulé ici : il exige des identifiants
 * sandbox et fait l'objet de la phase 6. Aucun paiement n'est marqué payé.
 */
const SUPABASE_URL = "https://ymrrjhxzuvjpgnjebnnm.supabase.co";
const KEY = process.env.SUPABASE_PUBLISHABLE || "sb_publishable_z-oUKWzinJghdmdKPaYdiw_Ex9ckroi";
const PW = process.env.QA_PASSWORD || "QA-Test-2026!x";
const ACC = {
  admin: "qa.admin@godepanne.test",
  client: "qa.client@godepanne.test",
  tech: "qa.tech@godepanne.test",
};

const out = [];
function rec(id, title, ok, detail) {
  out.push({ id, title, ok, detail });
  console.log(`  ${ok ? "\x1b[32mPASS\x1b[0m" : "\x1b[31mFAIL\x1b[0m"}  [${id}] ${title}${detail ? "\n         ↳ " + detail : ""}`);
}
async function body(r) { const t = await r.text(); if (!t) return null; try { return JSON.parse(t); } catch { return { message: t }; } }
async function login(email) {
  const r = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: "POST", headers: { apikey: KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password: PW }),
  });
  const d = await body(r);
  if (!d?.access_token) throw new Error("Connexion impossible pour " + email + " : " + (d?.error_description || r.status));
  return { token: d.access_token, id: d.user.id };
}
const H = (t) => ({ apikey: KEY, Authorization: `Bearer ${t}`, "Content-Type": "application/json" });
async function post(t, path, payload, prefer) {
  const r = await fetch(SUPABASE_URL + path, { method: "POST", headers: Object.assign(H(t), prefer ? { Prefer: prefer } : {}), body: JSON.stringify(payload) });
  return { ok: r.ok, status: r.status, data: await body(r) };
}
async function rpc(t, fn, args) { return post(t, `/rest/v1/rpc/${fn}`, args || {}); }
async function get(t, path) {
  const r = await fetch(SUPABASE_URL + path, { headers: H(t) });
  return { ok: r.ok, status: r.status, data: await body(r) };
}
async function patch(t, path, payload) {
  const r = await fetch(SUPABASE_URL + path, { method: "PATCH", headers: Object.assign(H(t), { Prefer: "return=representation" }), body: JSON.stringify(payload) });
  return { ok: r.ok, status: r.status, data: await body(r) };
}

console.log("Go Dépanne — bout en bout (hors SasPay)");

const admin = await login(ACC.admin);
const client = await login(ACC.client);
const tech = await login(ACC.tech);
console.log(`\nSessions ouvertes : admin=${admin.id.slice(0, 8)} client=${client.id.slice(0, 8)} technicien=${tech.id.slice(0, 8)}\n`);

/* 1. Création de mission par le client (insert direct autorisé par le RLS) */
const desc = "QA bout-en-bout " + new Date().toISOString();
const create = await post(client.token, "/rest/v1/missions", {
  client_id: client.id, client_name: "QA Client", service_type: "plomberie",
  description: desc, address: "Secteur 15, Ouagadougou", city: "Ouagadougou",
  lat: 12.3714, lng: -1.5197, indicative_price: 20000,
}, "return=representation");
const mission = Array.isArray(create.data) ? create.data[0] : null;
rec("E1", "Le client crée une mission depuis la session mobile",
  create.ok && !!mission,
  mission ? `mission ${mission.id} · statut=${mission.status} · paiement=${mission.payment_status} · prix indicatif=${mission.indicative_price}` : `HTTP ${create.status} ${JSON.stringify(create.data)}`);

if (mission) {
  const ev = await get(admin.token, `/rest/v1/mission_events?select=event,from_value,to_value,created_at&mission_id=eq.${mission.id}&order=created_at.asc`);
  rec("E2", "L'historique de la mission est créé automatiquement",
    ev.ok && Array.isArray(ev.data) && ev.data.length >= 1,
    Array.isArray(ev.data) ? ev.data.map((e) => e.event + (e.to_value ? "=" + e.to_value : "")).join(" → ") : "aucun évènement");

  /* 2. Le technicien accepte (mais son dossier n'est pas validé → refus attendu) */
  const techState0 = await get(admin.token, `/rest/v1/technicians?select=verified,verification_status&id=eq.${tech.id}`);
  const alreadyVerified = techState0.data?.[0]?.verified === true;
  const respondUnverified = await rpc(tech.token, "respond_to_mission", { p_mission_id: mission.id, p_accept: true, p_agreed_price: 22000 });
  if (alreadyVerified) {
    out.push({ id: "E3", title: "Un technicien non vérifié ne peut pas accepter une mission", ok: null, detail: "état QA déjà vérifié (exécution précédente) — relancer tests/reset_qa_state.sql" });
    console.log("  \x1b[33mSKIP\x1b[0m  [E3] Un technicien non vérifié ne peut pas accepter une mission\n         ↳ état QA déjà vérifié : exécuter tests/reset_qa_state.sql avant la campagne");
  } else {
    rec("E3", "Un technicien non vérifié ne peut pas accepter une mission",
      !respondUnverified.ok,
      `HTTP ${respondUnverified.status} — ${respondUnverified.data?.message || ""}`);
  }

  /* 2bis. Le technicien transmet son dossier KYC (recto + verso + type) */
  const submit = await rpc(tech.token, "save_kyc_side", { p_side: "front", p_path: `kyc/${tech.id}/recto-qa.jpg` });
  const submit2 = await rpc(tech.token, "save_kyc_side", { p_side: "back", p_path: `kyc/${tech.id}/verso-qa.jpg` });
  const dossier = await rpc(tech.token, "submit_kyc_dossier", { p_doc_type: "cnib" });
  const dstate = await get(admin.token, `/rest/v1/technicians?select=verification_status&id=eq.${tech.id}`);
  // `save_kyc_side` bascule déjà le dossier en 'pending' dès que recto+verso
  // existent ; `submit_kyc_dossier` refuse alors un second envoi (attendu).
  rec("E3a", "Le technicien transmet son dossier KYC (recto/verso via ses propres fonctions)",
    submit.ok && submit2.ok && dstate.data?.[0]?.verification_status === "pending",
    `statut=${dstate.data?.[0]?.verification_status} · chemins=${submit2.data?.front || "?"} + ${submit2.data?.back || "?"} · second envoi : ${dossier.ok ? "accepté" : "refusé (attendu : " + (dossier.data?.message || dossier.status) + ")"}`);

  /* 2ter. KYC complet : refus motivé, puis approbation par l'administrateur */
  const rejectNote = "QA : première soumission volontairement refusée.";
  const rejectKyc = await rpc(admin.token, "review_kyc_dossier", { p_uid: tech.id, p_decision: "rejected", p_note: rejectNote });
  const approveKyc = await rpc(admin.token, "review_kyc_dossier", { p_uid: tech.id, p_decision: "approved", p_note: null });
  const techRow = await get(admin.token, `/rest/v1/technicians?select=verified,verification_status,kyc_reviewed_by&id=eq.${tech.id}`);
  const hist = await get(admin.token, `/rest/v1/kyc_reviews?select=action,note&technician_id=eq.${tech.id}&order=created_at.asc`);
  rec("E3b", "Cycle KYC complet : refus motivé puis approbation, historique conservé",
    rejectKyc.ok && approveKyc.ok && techRow.data?.[0]?.verified === true && Array.isArray(hist.data) && hist.data.length >= 2,
    `statut=${techRow.data?.[0]?.verification_status} · vérifié=${techRow.data?.[0]?.verified} · décisions=${Array.isArray(hist.data) ? hist.data.map((h) => h.action).join(" → ") : "?"} · signé par=${String(techRow.data?.[0]?.kyc_reviewed_by || "").slice(0, 8)}`);

  /* 2ter. Le technicien ne peut pas se rendre disponible sans passer par le parcours normal ?  */
  const techSelfVerify = await rpc(tech.token, "review_kyc_dossier", { p_uid: tech.id, p_decision: "approved", p_note: null });
  rec("E3c", "Le technicien ne peut pas s'auto-valider (même après approbation)",
    !techSelfVerify.ok,
    `HTTP ${techSelfVerify.status} — ${techSelfVerify.data?.message || ""}`);

  /* 2quater. Le technicien accepte maintenant la mission */
  const respond = await rpc(tech.token, "respond_to_mission", { p_mission_id: mission.id, p_accept: true, p_agreed_price: 22000 });
  const afterRespond = await get(admin.token, `/rest/v1/missions?select=status,agreed_price,technician_id&id=eq.${mission.id}`);
  rec("E3d", "Après validation KYC, le technicien obtient la mission au prix convenu",
    afterRespond.data?.[0]?.status === "accepted" && Number(afterRespond.data[0].agreed_price) === 22000,
    `réponse=${JSON.stringify(respond.data)} · en base : statut=${afterRespond.data?.[0]?.status} prix=${afterRespond.data?.[0]?.agreed_price}`);

  /* 3. L'administrateur peut-il forcer un statut incohérent ? */
  const badStatus = await rpc(admin.token, "update_mission_status", { p_mission_id: mission.id, p_status: "rembourse", p_reason: "test" });
  rec("E4", "Statut inconnu refusé par le serveur",
    !badStatus.ok,
    `HTTP ${badStatus.status} — ${badStatus.data?.message || ""}`);

  /* 4. Écriture directe d'un montant par le client : refusée */
  const clientPatch = await patch(client.token, `/rest/v1/missions?id=eq.${mission.id}`, { agreed_price: 1, commission_amount: 0 });
  const afterPatch = await get(client.token, `/rest/v1/missions?select=agreed_price,commission_amount,status&id=eq.${mission.id}`);
  const priceUnchanged = !!afterPatch.data?.[0] && Number(afterPatch.data[0].agreed_price) === 22000;
  rec("E5", "Le client ne peut pas modifier le montant convenu ni la commission",
    !clientPatch.ok && priceUnchanged,
    `tentative : HTTP ${clientPatch.status} ${JSON.stringify(clientPatch.data?.message || clientPatch.data || "")} · en base : agreed_price=${afterPatch.data?.[0]?.agreed_price ?? "null"} (inchangé) commission=${afterPatch.data?.[0]?.commission_amount}`);

  /* 5. Parcours espèces : la mission doit d'abord être terminée */
  const cashEarly = await rpc(client.token, "declare_cash_payment", { p_mission_id: mission.id });
  rec("E6", "Paiement espèces refusé tant que la mission n'est pas terminée",
    !cashEarly.ok,
    `HTTP ${cashEarly.status} — ${cashEarly.data?.message || ""}`);

  /* 6. Progression du statut jusqu'à la fin de l'intervention */
  const steps = [];
  for (const st of ["en_route", "in_progress", "completed"]) {
    const r = await rpc(tech.token, "update_mission_status", { p_mission_id: mission.id, p_status: st });
    steps.push(st + (r.ok ? "" : "(refus:" + (r.data?.message || r.status) + ")"));
  }
  const done = await get(admin.token, `/rest/v1/missions?select=status,agreed_price,commission_amount,commission_paid,payout_status&id=eq.${mission.id}`);
  const m2 = done.data?.[0] || {};
  const settingsRow = await get(admin.token, "/rest/v1/settings?select=commission_rate&id=eq.monetization");
  const rate = Number(settingsRow.data?.[0]?.commission_rate || 0);
  const expected = Math.round(Number(m2.agreed_price || 0) * rate);
  rec("E7", "Mission menée à son terme et commission calculée par commission_of()",
    m2.status === "completed" && Number(m2.commission_amount) === expected && Number(m2.commission_amount) > 0,
    `étapes : ${steps.join(" → ")} · commission=${m2.commission_amount} (attendu ${expected} pour ${m2.agreed_price} × ${rate}) · payée=${m2.commission_paid}`);

  /* 7. Paiement en espèces déclaré par le client → journal financier + commission due */
  const cash = await rpc(client.token, "declare_cash_payment", { p_mission_id: mission.id });
  const afterCash = await get(admin.token, `/rest/v1/missions?select=payment_status,payment_method,commission_amount&id=eq.${mission.id}`);
  const ledger = await get(admin.token, `/rest/v1/financial_ledger?select=event_type,gross_amount,commission_rate,commission_delta,net_amount,balance_after&mission_id=eq.${mission.id}`);
  const techPriv = await get(admin.token, `/rest/v1/technician_private?select=commission_due,total_earnings&id=eq.${tech.id}`);
  const l = Array.isArray(ledger.data) ? ledger.data[0] : null;
  rec("E8", "Paiement espèces : statut mis à jour, écriture comptable et dette de commission",
    cash.ok && afterCash.data?.[0]?.payment_status === "cash" && l && l.event_type === "cash_declared" && Number(techPriv.data?.[0]?.commission_due) > 0,
    `mission : ${afterCash.data?.[0]?.payment_status}/${afterCash.data?.[0]?.payment_method} · ledger : ${l ? l.event_type + " brut=" + l.gross_amount + " taux=" + l.commission_rate + " commission=" + l.commission_delta + " net=" + l.net_amount : "aucune écriture"} · commission due technicien=${techPriv.data?.[0]?.commission_due}`);

  /* 8. Double déclaration espèces refusée */
  const cashTwice = await rpc(client.token, "declare_cash_payment", { p_mission_id: mission.id });
  rec("E9", "Double paiement refusé (protection anti-doublon espèces)",
    !cashTwice.ok,
    `HTTP ${cashTwice.status} — ${cashTwice.data?.message || ""}`);

  /* 9. Le tableau de bord voit la mission et son historique complet */
  const ev2 = await get(admin.token, `/rest/v1/mission_events?select=event,from_value,to_value,note&mission_id=eq.${mission.id}&order=created_at.asc`);
  const types = Array.isArray(ev2.data) ? Array.from(new Set(ev2.data.map((e) => e.event))) : [];
  rec("E9b", "Le tableau de bord dispose de l'historique complet de la mission",
    types.includes("created") && types.includes("status") && types.includes("payment_status") && types.includes("commission"),
    `évènements vus par l'admin : ${types.join(", ")}`);

  /* 10. Aucun paiement numérique n'a été créé par le test */
  const pays = await get(admin.token, `/rest/v1/payments?select=id,status&mission_id=eq.${mission.id}`);
  rec("E9c", "Aucune transaction SasPay créée, aucun statut payé forgé",
    pays.ok && Array.isArray(pays.data) && pays.data.length === 0,
    `paiements liés : ${Array.isArray(pays.data) ? pays.data.length : "?"} — le tronçon SasPay relève de la phase 6`);
}

/* 9. Statistiques et cohérence vues par le tableau de bord */
const stats = await rpc(admin.token, "admin_dashboard_stats");
if (stats.ok) {
  const s = stats.data;
  const missions = await get(admin.token, "/rest/v1/missions?select=id&limit=1000");
  const realCount = Array.isArray(missions.data) ? missions.data.length : null;
  rec("E10", "Les statistiques du tableau de bord correspondent aux lignes réelles",
    realCount !== null && Number(s.missions.total) === realCount,
    `admin_dashboard_stats.missions.total=${s.missions.total} · lignes missions lisibles=${realCount} · clients=${s.users.clients} · techniciens=${s.technicians.total}`);
} else {
  rec("E10", "Statistiques", false, `HTTP ${stats.status}`);
}

/* 10. Calcul de commission : la règle serveur est appliquée et figée */
const rateRow = await get(admin.token, "/rest/v1/settings?select=commission_rate,premium_commission_rate&id=eq.monetization");
const settings = rateRow.data?.[0] || {};
rec("E11", "Taux de commission lus dans settings (aucun taux codé en dur dans l'interface)",
  !!settings.commission_rate,
  `standard=${settings.commission_rate} · premium=${settings.premium_commission_rate}`);

const fail = out.filter((r) => r.ok === false).length;
const skipped = out.filter((r) => r.ok === null).length;
console.log("\n" + "─".repeat(64));
console.log(`Bout en bout : ${out.length - fail - skipped} réussi(s) · ${fail} échec(s) · ${skipped} ignoré(s)`);
console.log("Rappel : le tronçon SasPay (paiement → webhook → confirmation) n'est pas exécuté ici.");
if (process.env.TEST_JSON_OUT) {
  const { writeFileSync } = await import("node:fs");
  writeFileSync(process.env.TEST_JSON_OUT, JSON.stringify(out, null, 2));
}
process.exit(fail === 0 ? 0 : 1);

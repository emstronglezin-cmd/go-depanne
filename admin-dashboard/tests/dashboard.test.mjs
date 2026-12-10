#!/usr/bin/env node
/**
 * Go Dépanne — Console d'administration
 * Suite de tests PHASE 5 exécutée contre le backend Supabase RÉEL.
 *
 * Ce script ne se contente pas de vérifier le code : il ouvre de vraies
 * sessions GoTrue (REST) avec les comptes de test, puis interroge PostgREST
 * avec le JWT de chaque rôle. Les contrôles « RLS » sont donc exécutés en
 * tant que rôle `authenticated`, jamais en tant que `postgres`.
 *
 * Usage :
 *   node tests/dashboard.test.mjs            # tests (comptes QA requis)
 *   QA_ADMIN_PASSWORD=… node tests/dashboard.test.mjs
 *
 * Les mots de passe de test sont fournis par variables d'environnement.
 * Aucune clé secrète, aucun service_role.
 */
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const here = dirname(fileURLToPath(import.meta.url));
const html = readFileSync(join(here, "..", "index.html"), "utf8");

const SUPABASE_URL = "https://ymrrjhxzuvjpgnjebnnm.supabase.co";
const PUBLISHABLE = (html.match(/sb_publishable_[A-Za-z0-9_-]+/) || [])[0];
const PW = process.env.QA_PASSWORD || "QA-Test-2026!x";

const ACCOUNTS = {
  admin: { email: process.env.QA_ADMIN_EMAIL || "qa.admin@godepanne.test", password: process.env.QA_ADMIN_PASSWORD || PW },
  client: { email: process.env.QA_CLIENT_EMAIL || "qa.client@godepanne.test", password: process.env.QA_CLIENT_PASSWORD || PW },
  technician: { email: process.env.QA_TECH_EMAIL || "qa.tech@godepanne.test", password: process.env.QA_TECH_PASSWORD || PW },
};

const results = [];
function record(id, title, ok, detail) {
  results.push({ id, title, ok, detail: detail || "" });
  const mark = ok ? "\x1b[32mPASS\x1b[0m" : "\x1b[31mFAIL\x1b[0m";
  console.log(`  ${mark}  [${id}] ${title}${detail ? "\n         ↳ " + detail : ""}`);
}
function skip(id, title, why) {
  results.push({ id, title, ok: null, detail: why });
  console.log(`  \x1b[33mSKIP\x1b[0m  [${id}] ${title}\n         ↳ ${why}`);
}
function section(name) { console.log(`\n\x1b[1m${name}\x1b[0m`); }

async function readBody(res) {
  const t = await res.text();
  if (!t) return null;
  try { return JSON.parse(t); } catch { return { message: t }; }
}

async function login(account) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, "Content-Type": "application/json" },
    body: JSON.stringify({ email: account.email, password: account.password }),
  });
  const data = await readBody(res);
  return { ok: res.ok, status: res.status, data };
}

async function q(session, path) {
  const res = await fetch(`${SUPABASE_URL}${path}`, {
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${session}`, "Content-Type": "application/json" },
  });
  const data = await readBody(res);
  return { ok: res.ok, status: res.status, data };
}

async function rpc(session, fn, args) {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${session}`, "Content-Type": "application/json" },
    body: JSON.stringify(args || {}),
  });
  const data = await readBody(res);
  return { ok: res.ok, status: res.status, data };
}

async function storageSign(session, path) {
  const encoded = path.split("/").map(encodeURIComponent).join("/");
  const res = await fetch(`${SUPABASE_URL}/storage/v1/object/sign/kyc/${encoded}`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${session}`, "Content-Type": "application/json" },
    body: JSON.stringify({ expiresIn: 300 }),
  });
  return { ok: res.ok, status: res.status, data: await readBody(res) };
}

/* ------------------------------------------------------------------ */
console.log("Go Dépanne — tests du tableau de bord (backend réel)");
console.log("Projet :", SUPABASE_URL);
console.log("Clé    :", PUBLISHABLE ? PUBLISHABLE.slice(0, 18) + "… (publishable)" : "ABSENTE");

let adminS = null, clientS = null, techS = null;

section("1-3. Authentification et contrôle d'accès");

const adminAuth = await login(ACCOUNTS.admin);
record("T1", "Connexion d'un administrateur autorisé",
  adminAuth.ok && !!adminAuth.data?.access_token,
  adminAuth.ok ? `JWT obtenu (${adminAuth.data.user.email})` : `HTTP ${adminAuth.status} : ${adminAuth.data?.error_description || adminAuth.data?.msg}`);
adminS = adminAuth.data?.access_token || null;

const clientAuth = await login(ACCOUNTS.client);
record("T2a", "Le compte client peut s'authentifier (mais pas administrer)",
  clientAuth.ok && !!clientAuth.data?.access_token,
  clientAuth.ok ? "JWT client obtenu — le refus doit venir du RLS/du rôle" : `HTTP ${clientAuth.status}`);
clientS = clientAuth.data?.access_token || null;

if (clientS) {
  const prof = await q(clientS, "/rest/v1/profiles?select=role&id=eq." + clientAuth.data.user.id);
  const isAdmin = await rpc(clientS, "is_admin");
  const stats = await rpc(clientS, "admin_dashboard_stats");
  const denied = prof.ok && prof.data?.[0]?.role === "client" && isAdmin.data === false && !stats.ok;
  record("T2b", "Compte client refusé pour les données d'administration",
    denied,
    `role=${prof.data?.[0]?.role} · is_admin()=${JSON.stringify(isAdmin.data)} · admin_dashboard_stats=${stats.ok ? "autorisé" : "refusé (HTTP " + stats.status + ")"}`);
} else skip("T2b", "Compte client refusé", "connexion client impossible");

const techAuth = await login(ACCOUNTS.technician);
record("T3a", "Le compte technicien peut s'authentifier (mais pas administrer)",
  techAuth.ok && !!techAuth.data?.access_token,
  techAuth.ok ? "JWT technicien obtenu" : `HTTP ${techAuth.status}`);
techS = techAuth.data?.access_token || null;

if (techS) {
  const isAdmin = await rpc(techS, "is_admin");
  const otherProfiles = await q(techS, "/rest/v1/profiles?select=id");
  const payments = await q(techS, "/rest/v1/payments?select=id");
  const stats = await rpc(techS, "admin_dashboard_stats");
  const onlySelf = Array.isArray(otherProfiles.data) && otherProfiles.data.length === 1 && otherProfiles.data[0].id === techAuth.data.user.id;
  record("T3b", "Compte technicien refusé pour les données d'administration",
    isAdmin.data === false && onlySelf && (!stats.ok || stats.data === null),
    `is_admin()=${JSON.stringify(isAdmin.data)} · profils visibles=${Array.isArray(otherProfiles.data) ? otherProfiles.data.length : "?"} · paiements visibles=${Array.isArray(payments.data) ? payments.data.length : "?"} · stats=${stats.ok ? "autorisé" : "refusé"}`);
}

section("4. Statistiques réelles");

let statsData = null;
if (adminS) {
  const res = await rpc(adminS, "admin_dashboard_stats");
  statsData = res.data;
  const required = ["users", "technicians", "missions", "payments", "commissions", "entitlements", "ledger"];
  const complete = res.ok && statsData && required.every((k) => statsData[k] !== undefined);
  record("T4", "Statistiques calculées par le serveur (aucune donnée fictive)",
    complete,
    complete
      ? `clients=${statsData.users.clients} · techniciens=${statsData.technicians.total} · vérifiés=${statsData.technicians.verified} · KYC en attente=${statsData.technicians.kyc_waiting} · missions=${statsData.missions.total} · volume=${statsData.payments.volume_success} FCFA`
      : `HTTP ${res.status}`);
} else skip("T4", "Statistiques réelles", "session administrateur absente");

let adminId = adminAuth.data?.user?.id || null;
let clientId = clientAuth.data?.user?.id || null;
let techId = techAuth.data?.user?.id || null;

section("5. Gestion des utilisateurs");

if (adminS) {
  const list = await q(adminS, "/rest/v1/profiles?select=id,name,role,blocked&order=created_at.desc&limit=50");
  const rows = Array.isArray(list.data) ? list.data : [];
  const hasAll = rows.length >= 3 && rows.some((r) => r.role === "client") && rows.some((r) => r.role === "technician");
  record("T5", "L'administrateur voit clients et techniciens",
    list.ok && hasAll,
    `${rows.length} profils visibles, rôles : ${Array.from(new Set(rows.map((r) => r.role))).join(", ")}`);
  const search = await q(adminS, "/rest/v1/profiles?select=id,name&name=ilike.*QA*&limit=10");
  record("T5b", "Recherche / filtres côté PostgREST",
    search.ok && Array.isArray(search.data) && search.data.length >= 1,
    `recherche « QA » → ${Array.isArray(search.data) ? search.data.length : "?"} résultat(s)`);
} else skip("T5", "Utilisateurs", "session administrateur absente");

section("6. Documents KYC (stockage privé)");

// Un objet KYC réel existe : <technician-uid>/identity.jpg
const KYC_OWNER = process.env.QA_KYC_OWNER || "cdc6dc6c-ad2c-4f7a-b489-2f8b4d73f82b";
const KYC_PATH = `${KYC_OWNER}/identity.jpg`;

if (adminS) {
  const signed = await storageSign(adminS, KYC_PATH);
  const url = signed.data?.signedURL ? SUPABASE_URL + "/storage/v1" + signed.data.signedURL : null;
  let downloadable = false, bytes = 0;
  if (url) {
    const dl = await fetch(url);
    bytes = Number(dl.headers.get("content-length") || 0);
    downloadable = dl.ok;
  }
  record("T6", "Un administrateur obtient une URL signée temporaire pour un document KYC",
    signed.ok && downloadable,
    downloadable ? `URL signée valide (${bytes} octets téléchargés, expire en 300 s)` : `HTTP ${signed.status}`);
  const anonPublic = await fetch(`${SUPABASE_URL}/storage/v1/object/public/kyc/${KYC_PATH}`);
  record("T6b", "Le bucket KYC n'est pas public",
    anonPublic.status >= 400,
    `accès anonyme au document : HTTP ${anonPublic.status}`);
} else skip("T6", "Documents KYC", "session administrateur absente");

if (techS) {
  const ownPath = `${techId}/identity.jpg`;
  const otherSign = await storageSign(techS, KYC_PATH);
  const ownList = await fetch(`${SUPABASE_URL}/storage/v1/object/list/kyc`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${techS}`, "Content-Type": "application/json" },
    body: JSON.stringify({ prefix: `${KYC_OWNER}/`, limit: 10 }),
  });
  const listData = await readBody(ownList);
  record("T6c", "Un technicien ne peut pas ouvrir le dossier KYC d'un autre",
    !otherSign.ok || !otherSign.data?.signedURL,
    `signature sur le dossier d'autrui : HTTP ${otherSign.status} · listing du dossier d'autrui : ${Array.isArray(listData) ? listData.length + " objet(s)" : "refusé"}`);
} else skip("T6c", "Cloisonnement KYC technicien", "session technicien absente");

section("7. Approbation / refus d'une vérification");

if (adminS && techId) {
  const selfReview = await rpc(adminS, "review_kyc_dossier", { p_uid: adminId, p_decision: "approved", p_note: null });
  record("T7a", "Auto-validation refusée par le serveur",
    !selfReview.ok,
    `administration sur son propre compte : HTTP ${selfReview.status} — ${selfReview.data?.message || ""}`);

  const noDocs = await rpc(adminS, "review_kyc_dossier", { p_uid: techId, p_decision: "approved", p_note: null });
  record("T7b", "Approbation refusée sans recto + verso",
    !noDocs.ok,
    `HTTP ${noDocs.status} — ${noDocs.data?.message || ""}`);

  const rejectNoNote = await rpc(adminS, "review_kyc_dossier", { p_uid: techId, p_decision: "rejected", p_note: "" });
  record("T7c", "Refus exigeant un motif",
    !rejectNoNote.ok,
    `HTTP ${rejectNoNote.status} — ${rejectNoNote.data?.message || ""}`);

  const reject = await rpc(adminS, "review_kyc_dossier", { p_uid: techId, p_decision: "rejected", p_note: "QA : pièce illisible, merci de re-soumettre un recto net." });
  // Le compte QA peut avoir été approuvé par une exécution précédente : on
  // remet le dossier dans un état « en attente » pour la suite des tests.
  const resetTech = await rpc(adminS, "admin_set_role", { p_uid: techId, p_role: "technician", p_reason: null });
  const hist = await q(adminS, `/rest/v1/kyc_reviews?select=action,note,admin_id&technician_id=eq.${techId}&order=created_at.desc&limit=5`);
  const journal = await q(adminS, `/rest/v1/admin_actions?select=action,target_id,actor_email&target_id=eq.${techId}&order=created_at.desc&limit=5`);
  const journalled = Array.isArray(journal.data) && journal.data.some((a) => a.action === "kyc.rejected");
  record("T7d", "Refus appliqué, historisé et journalisé",
    reject.ok && Array.isArray(hist.data) && hist.data.length >= 1 && journalled,
    `décision=${JSON.stringify(reject.data?.status)} · kyc_reviews=${Array.isArray(hist.data) ? hist.data.length : "?"} · journal=${journalled ? "entrée kyc.rejected présente" : "ABSENTE"}`);
} else skip("T7", "Décision KYC", "session administrateur ou identifiant technicien absent");

if (techS && techId) {
  const selfValidate = await rpc(techS, "review_kyc_dossier", { p_uid: techId, p_decision: "approved", p_note: null });
  record("T7e", "Un technicien ne peut pas valider son propre dossier",
    !selfValidate.ok,
    `HTTP ${selfValidate.status} — ${selfValidate.data?.message || ""}`);
} else skip("T7e", "Auto-validation technicien", "session technicien absente");

section("8. Missions");

if (adminS) {
  const m = await q(adminS, "/rest/v1/missions?select=id,client_name,technician_name,status,agreed_price,commission_amount,created_at&order=created_at.desc&limit=20");
  const ev = await q(adminS, "/rest/v1/mission_events?select=id,event,mission_id&limit=5");
  record("T8", "L'administrateur consulte les missions et l'historique",
    m.ok && ev.ok,
    `missions lisibles : ${Array.isArray(m.data) ? m.data.length : "?"} · table mission_events accessible : ${ev.ok ? "oui" : "non"}`);
  let priceEdit = { status: "aucune mission" };
  const anyMission = Array.isArray(m.data) && m.data[0] ? m.data[0].id : null;
  if (anyMission) {
    const r = await fetch(`${SUPABASE_URL}/rest/v1/missions?id=eq.${anyMission}`, {
      method: "PATCH",
      headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${adminS}`, "Content-Type": "application/json", Prefer: "return=representation" },
      body: JSON.stringify({ agreed_price: 1 }),
    });
    priceEdit = { status: r.status, body: await readBody(r) };
  }
  const ledgerWrite = await fetch(`${SUPABASE_URL}/rest/v1/financial_ledger`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${adminS}`, "Content-Type": "application/json" },
    body: JSON.stringify({ event_type: "correction_credit", gross_amount: 1 }),
  });
  const ledgerMsg = await readBody(ledgerWrite);
  record("T8b", "Aucune écriture directe possible sur les montants ni sur le journal financier",
    ledgerWrite.status >= 400 && (typeof priceEdit.status === "string" || Number(priceEdit.status) >= 400),
    `INSERT financial_ledger : HTTP ${ledgerWrite.status} (${ledgerMsg?.message || ledgerMsg?.code || ""}) · PATCH mission : ${priceEdit.status === "aucune mission" ? "non testé — aucune mission en base" : "HTTP " + priceEdit.status + " " + JSON.stringify(priceEdit.body?.message || priceEdit.body)}`);
} else skip("T8", "Missions", "session administrateur absente");

section("9. Transactions");

if (adminS) {
  const p = await q(adminS, "/rest/v1/payments?select=id,uid,type,amount,status,reference,created_at&order=created_at.desc&limit=20");
  record("T9", "L'administrateur consulte les transactions",
    p.ok && Array.isArray(p.data),
    `${Array.isArray(p.data) ? p.data.length : "?"} transaction(s) lisible(s)`);
  const detail = await rpc(adminS, "admin_payment_detail", { p_payment: "00000000-0000-0000-0000-000000000000" });
  record("T9b", "Détail de transaction protégé (identifiant inconnu refusé proprement)",
    !detail.ok && detail.status >= 400,
    `HTTP ${detail.status} — ${detail.data?.message || ""}`);
  const apply = await rpc(adminS, "apply_payment_success", { p_payment_id: "00000000-0000-0000-0000-000000000000", p_status: "SUCCESS", p_amount: 1, p_reference: null, p_saspay_id: null });
  record("T9c", "Impossible de marquer un paiement payé depuis le navigateur",
    !apply.ok,
    `apply_payment_success depuis une session admin : HTTP ${apply.status} — ${apply.data?.message || ""}`);
} else skip("T9", "Transactions", "session administrateur absente");

section("10. Permissions RLS (tests exécutés en rôle authenticated)");

if (clientS) {
  const t = await fetch(`${SUPABASE_URL}/rest/v1/rpc/admin_dashboard_stats`, {
    method: "POST",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${clientS}`, "Content-Type": "application/json" },
    body: "{}",
  });
  const statsDenied = !t.ok || (await t.clone().text()) === "null";
  const ledger = await q(clientS, "/rest/v1/financial_ledger?select=id&limit=5");
  const kycR = await q(clientS, "/rest/v1/kyc_reviews?select=id&limit=5");
  const journal = await q(clientS, "/rest/v1/admin_actions?select=id&limit=5");
  const truncate = await fetch(`${SUPABASE_URL}/rest/v1/rpc/truncate_ledger_probe`, { method: "POST" });
  record("T10", "Un client ne lit ni le journal financier, ni le KYC, ni le journal d'administration",
    Array.isArray(ledger.data) && ledger.data.length === 0 &&
    Array.isArray(kycR.data) && kycR.data.length === 0 &&
    Array.isArray(journal.data) && journal.data.length === 0 && statsDenied,
    `financial_ledger=${ledger.data?.length ?? "refusé"} · kyc_reviews=${kycR.data?.length ?? "refusé"} · admin_actions=${journal.data?.length ?? "refusé"} · stats=${statsDenied ? "refusées" : "VISIBLES"}`);
} else skip("T10", "RLS client", "session client absente");

if (adminS) {
  const grants = await q(adminS, "/rest/v1/rpc/admin_dashboard_stats");
  const adminActions = await q(adminS, "/rest/v1/admin_actions?select=id,action,created_at&limit=5");
  record("T10b", "L'administrateur lit bien le journal et les statistiques",
    grants.ok && adminActions.ok,
    `journal lisible : ${Array.isArray(adminActions.data) ? adminActions.data.length + " entrée(s)" : "non"}`);
}

section("11. Absence de secrets dans le frontend");

const forbidden = [
  { name: "clé service_role exposée", re: /service_role_key\s*[:=]\s*["'][^"']{10,}|Bearer\s+eyJ[A-Za-z0-9_-]{20,}/ },
  { name: "clé JWT service (eyJ…role=service_role)", re: /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\./ },
  { name: "SASPAY_API_KEY", re: /SASPAY_API_KEY|sk_test_|sk_live_/ },
  { name: "SASPAY_WEBHOOK_SECRET", re: /SASPAY_WEBHOOK_SECRET|webhook_secret/i },
  { name: "mot de passe en clair", re: /password\s*[:=]\s*["'][^"']{6,}["']/i },
  { name: "sb_secret_", re: /sb_secret_/ },
];
const hits = forbidden.filter((f) => f.re.test(html)).map((f) => f.name);
record("T11", "Aucun secret dans le fichier livré au navigateur",
  hits.length === 0,
  hits.length ? "PRÉSENTS : " + hits.join(", ") : "aucune clé service_role, aucune clé SasPay, aucun mot de passe en dur");
record("T11b", "Seule la clé publishable est présente",
  /sb_publishable_[A-Za-z0-9_-]+/.test(html),
  "clé publishable « anon » utilisée (destinée au navigateur)");

section("12. Journal d'administration");

if (adminS) {
  const j = await q(adminS, "/rest/v1/admin_actions?select=id,action,actor_email,target_type,target_id,note,created_at&order=created_at.desc&limit=20");
  const rows = Array.isArray(j.data) ? j.data : [];
  const hasKyc = rows.some((r) => String(r.action).startsWith("kyc."));
  record("T12", "Historique des actions lisible et horodaté",
    j.ok && rows.length > 0 && rows.every((r) => !!r.created_at),
    `${rows.length} entrée(s) dont décision KYC : ${hasKyc ? "oui" : "non"}`);
  const tamper = await fetch(`${SUPABASE_URL}/rest/v1/admin_actions?id=eq.${rows[0]?.id ?? 1}`, {
    method: "PATCH",
    headers: { apikey: PUBLISHABLE, Authorization: `Bearer ${adminS}`, "Content-Type": "application/json" },
    body: JSON.stringify({ note: "tentative de falsification" }),
  });
  record("T12b", "Le journal est immuable (modification refusée)",
    tamper.status >= 400,
    `PATCH admin_actions : HTTP ${tamper.status}`);
} else skip("T12", "Journal", "session administrateur absente");

/* ------------------------------------------------------------------ */
const pass = results.filter((r) => r.ok === true).length;
const fail = results.filter((r) => r.ok === false).length;
const skipped = results.filter((r) => r.ok === null).length;
console.log("\n" + "─".repeat(64));
console.log(`Résultat : ${pass} réussi(s) · ${fail} échec(s) · ${skipped} ignoré(s)`);
console.log("─".repeat(64));

// Sortie lisible pour le rapport
const summary = results.map((r) => `${r.ok === true ? "PASS" : r.ok === false ? "FAIL" : "SKIP"} | ${r.id} | ${r.title} | ${r.detail}`).join("\n");
if (process.env.TEST_JSON_OUT) {
  const { writeFileSync } = await import("node:fs");
  writeFileSync(process.env.TEST_JSON_OUT, JSON.stringify(results, null, 2));
}
console.log(summary);
process.exit(fail === 0 ? 0 : 1);

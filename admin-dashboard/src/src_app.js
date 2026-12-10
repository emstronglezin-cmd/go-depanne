  "use strict";
  /* =====================================================================
     Go Dépanne — Console d'administration (client statique, sans framework)
     ---------------------------------------------------------------------
     Principes de sécurité appliqués :
      1. Aucune clé service_role, aucun secret : uniquement la clé
         publishable + le JWT de l'administrateur connecté.
      2. Toutes les lectures passent par PostgREST : le RLS décide.
      3. Toutes les écritures passent par des RPC SECURITY DEFINER
         (jamais d'UPDATE direct sur les tables sensibles).
      4. Le statut d'un paiement n'est JAMAIS déduit localement : on lit la
         base, ou on demande une vérification serveur (Edge Function).
      5. Documents KYC : URL signées de courte durée, jamais rendues publiques.
     ===================================================================== */

  const SUPABASE_URL = "https://ymrrjhxzuvjpgnjebnnm.supabase.co";
  const SUPABASE_KEY = "sb_publishable_z-oUKWzinJghdmdKPaYdiw_Ex9ckroi"; // clé publishable (publique)
  const SESSION_KEY = "gd_admin_session_v1";
  const IDLE_LIMIT_MS = 20 * 60 * 1000; // déconnexion après 20 min d'inactivité
  const SIGNED_URL_TTL = 300;           // 5 minutes pour les documents KYC

  const state = {
    session: null,
    profile: null,
    stats: null,
    route: "#/overview",
    nav: [
      { id: "overview",    label: "Tableau de bord", icon: "grid" },
      { id: "users",       label: "Utilisateurs",    icon: "users" },
      { id: "kyc",         label: "Vérifications KYC", icon: "shield", badge: "kyc" },
      { id: "missions",    label: "Missions",        icon: "route" },
      { id: "payments",    label: "Paiements",       icon: "card" },
      { id: "commissions", label: "Commissions",     icon: "percent" },
      { id: "subscriptions", label: "Abonnements & boost", icon: "star" },
      { id: "settings",    label: "Paramètres",      icon: "sliders" },
      { id: "journal",     label: "Journal d'administration", icon: "book" }
    ],
    lastIdle: Date.now(),
    loading: 0
  };

  /* ------------------------- utilitaires ------------------------- */
  const $ = (sel, root) => (root || document).querySelector(sel);
  const $$ = (sel, root) => Array.prototype.slice.call((root || document).querySelectorAll(sel));

  function esc(value) {
    if (value === null || value === undefined) return "";
    return String(value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }
  function money(value) {
    const n = Number(value || 0);
    return new Intl.NumberFormat("fr-FR").format(Math.round(n)) + " FCFA";
  }
  function nfmt(value) {
    return new Intl.NumberFormat("fr-FR").format(Number(value || 0));
  }
  function pct(rate) {
    const p = Number(rate || 0) * 100;
    return (Number.isInteger(p) ? p.toFixed(0) : p.toFixed(1)) + " %";
  }
  function dt(iso) {
    if (!iso) return "—";
    const d = new Date(iso);
    if (isNaN(d.getTime())) return "—";
    return d.toLocaleString("fr-FR", { dateStyle: "short", timeStyle: "short" });
  }
  function dshort(iso) {
    if (!iso) return "—";
    const d = new Date(iso);
    if (isNaN(d.getTime())) return "—";
    return d.toLocaleDateString("fr-FR", { dateStyle: "medium" });
  }
  function rel(iso) {
    if (!iso) return "—";
    const d = new Date(iso).getTime();
    if (isNaN(d)) return "—";
    const diff = Date.now() - d;
    const min = Math.round(diff / 60000);
    if (Math.abs(min) < 1) return "à l'instant";
    if (Math.abs(min) < 60) return "il y a " + Math.abs(min) + " min";
    const h = Math.round(min / 60);
    if (Math.abs(h) < 24) return "il y a " + Math.abs(h) + " h";
    const j = Math.round(h / 24);
    if (Math.abs(j) < 30) return "il y a " + Math.abs(j) + " j";
    return dshort(iso);
  }
  function uidShort(id) {
    if (!id) return "—";
    return String(id).slice(0, 8) + "…";
  }
  function debounce(fn, ms) {
    let t = null;
    return function () {
      const args = arguments;
      clearTimeout(t);
      t = setTimeout(() => fn.apply(null, args), ms || 300);
    };
  }
  function badgeFor(kind, value) {
    const map = {
      role: { client: ["neutral", "Client"], technician: ["info", "Technicien"], admin: ["ok", "Administrateur"] },
      verification: {
        not_submitted: ["neutral", "Non soumis"], incomplete: ["warn", "Incomplet"],
        pending: ["warn", "En attente"], under_review: ["info", "En cours d'examen"],
        approved: ["ok", "Validé"], rejected: ["bad", "Refusé"],
        resubmission_required: ["warn", "À re-soumettre"]
      },
      mission: {
        pending: ["warn", "En attente"], accepted: ["info", "Acceptée"], en_route: ["info", "En route"],
        in_progress: ["info", "En cours"], completed: ["ok", "Terminée"],
        cancelled: ["bad", "Annulée"], refused: ["bad", "Refusée"]
      },
      payStatus: {
        unpaid: ["neutral", "Non payée"], pending: ["warn", "En attente"], paid: ["ok", "Payée"],
        cash: ["info", "Espèces"], failed: ["bad", "Échouée"]
      },
      payment: {
        PENDING: ["warn", "En attente"], SUCCESS: ["ok", "Confirmé"], FAILED: ["bad", "Échoué"],
        CANCELLED: ["bad", "Annulé"], EXPIRED: ["neutral", "Expiré"]
      },
      payType: {
        mission_full: ["info", "Mission"], commission: ["neutral", "Commission"],
        subscription: ["ok", "Abonnement"], boost: ["ok", "Mise en avant"]
      },
      dispute: {
        open: ["warn", "Ouvert"], under_review: ["info", "En examen"], resolved_upheld: ["ok", "Confirmé"],
        resolved_adjusted: ["ok", "Ajusté"], rejected: ["bad", "Rejeté"]
      }
    };
    const entry = (map[kind] || {})[value];
    if (!entry) return '<span class="badge badge-neutral">' + esc(value || "—") + "</span>";
    return '<span class="badge badge-' + entry[0] + '">' + esc(entry[1]) + "</span>";
  }

  /* --------------------- stockage résistant au sandbox --------------------- */
  const store = {
    get(k) { try { return sessionStorage.getItem(k); } catch (e) { return store._mem && store._mem[k] || null; } },
    set(k, v) { try { sessionStorage.setItem(k, v); } catch (e) { store._mem = store._mem || {}; store._mem[k] = v; } },
    del(k) { try { sessionStorage.removeItem(k); } catch (e) { if (store._mem) delete store._mem[k]; } }
  };

  /* ------------------------------ toasts ------------------------------ */
  function toast(message, kind, title) {
    const root = $("#toasts");
    if (!root) return;
    const el = document.createElement("div");
    el.className = "toast" + (kind ? " " + kind : "");
    const t = document.createElement("b");
    t.textContent = title || (kind === "bad" ? "Erreur" : kind === "ok" ? "Succès" : "Information");
    const p = document.createElement("div");
    p.textContent = message;
    el.appendChild(t);
    el.appendChild(p);
    root.appendChild(el);
    setTimeout(() => { el.style.opacity = "0"; setTimeout(() => el.remove(), 250); }, kind === "bad" ? 7000 : 4200);
  }

  /* --------------------------- dialogues --------------------------- */
  function closeOverlay() { const root = $("#overlayRoot"); if (root) root.innerHTML = ""; }

  function modal(opts) {
    return new Promise((resolve) => {
      const root = $("#overlayRoot");
      root.innerHTML = "";
      const back = document.createElement("div");
      back.className = "modal-backdrop";
      const box = document.createElement("div");
      box.className = "modal";
      const h = document.createElement("h3"); h.textContent = opts.title || "";
      box.appendChild(h);
      if (opts.message) { const p = document.createElement("p"); p.textContent = opts.message; box.appendChild(p); }

      let field = null;
      if (opts.field) {
        const lab = document.createElement("label");
        lab.className = "field";
        const sp = document.createElement("span"); sp.textContent = opts.field.label || "";
        const input = document.createElement(opts.field.multiline ? "textarea" : "input");
        input.className = opts.field.multiline ? "textarea" : "input";
        if (opts.field.type) input.type = opts.field.type;
        input.placeholder = opts.field.placeholder || "";
        input.value = opts.field.value || "";
        if (opts.field.options) {
          field = document.createElement("select");
          field.className = "select";
          opts.field.options.forEach((o) => {
            const opt = document.createElement("option");
            opt.value = o.value; opt.textContent = o.label;
            if (o.value === opts.field.value) opt.selected = true;
            field.appendChild(opt);
          });
          lab.appendChild(sp); lab.appendChild(field);
        } else {
          lab.appendChild(sp); lab.appendChild(input);
          field = input;
        }
        box.appendChild(lab);
      }

      const actions = document.createElement("div");
      actions.className = "actions";
      const cancel = document.createElement("button");
      cancel.className = "btn btn-ghost"; cancel.type = "button"; cancel.textContent = opts.cancelLabel || "Annuler";
      const okBtn = document.createElement("button");
      okBtn.className = "btn " + (opts.danger ? "btn-danger" : ""); okBtn.type = "button";
      okBtn.textContent = opts.confirmLabel || "Confirmer";
      actions.appendChild(cancel); actions.appendChild(okBtn);
      box.appendChild(actions);
      back.appendChild(box); root.appendChild(back);

      const done = (value) => { closeOverlay(); resolve(value); };
      cancel.onclick = () => done(null);
      back.onclick = (e) => { if (e.target === back) done(null); };
      okBtn.onclick = () => done(field ? (field.value || "").trim() : true);
      if (field) setTimeout(() => field.focus(), 40);
      else setTimeout(() => okBtn.focus(), 40);
      okBtn.dataset.default = "1";
      box.onkeydown = (e) => { if (e.key === "Enter" && !opts.field?.multiline) okBtn.click(); };
    });
  }

  function lightbox(url) {
    const root = $("#overlayRoot");
    root.innerHTML = "";
    const back = document.createElement("div");
    back.className = "lightbox";
    const close = document.createElement("button");
    close.className = "close-x"; close.textContent = "×";
    const img = document.createElement("img");
    img.src = url; img.alt = "Document";
    back.appendChild(close); back.appendChild(img);
    root.appendChild(back);
    close.onclick = closeOverlay;
    back.onclick = (e) => { if (e.target === back) closeOverlay(); };
  }

  /* =====================================================================
     COUCHE RESEAU
     ===================================================================== */
  let refreshing = null;

  function authHeaders(extra) {
    const headers = Object.assign({
      apikey: SUPABASE_KEY,
      "Content-Type": "application/json"
    }, extra || {});
    if (state.session && state.session.access_token) {
      headers.Authorization = "Bearer " + state.session.access_token;
    }
    return headers;
  }

  async function readBody(res) {
    const text = await res.text();
    if (!text) return null;
    try { return JSON.parse(text); } catch (e) { return { message: text }; }
  }

  function apiError(data, res) {
    const msg = (data && (data.message || data.msg || data.error_description || data.hint || data.error)) || ("Erreur HTTP " + res.status);
    const err = new Error(typeof msg === "string" ? msg : JSON.stringify(msg));
    err.status = res.status;
    err.detail = data;
    return err;
  }

  async function refreshSession() {
    if (!state.session || !state.session.refresh_token) return false;
    if (refreshing) return refreshing;
    refreshing = (async () => {
      try {
        const res = await fetch(SUPABASE_URL + "/auth/v1/token?grant_type=refresh_token", {
          method: "POST",
          headers: { apikey: SUPABASE_KEY, "Content-Type": "application/json" },
          body: JSON.stringify({ refresh_token: state.session.refresh_token })
        });
        const data = await readBody(res);
        if (!res.ok || !data || !data.access_token) return false;
        state.session = normalizeSession(data);
        store.set(SESSION_KEY, JSON.stringify(state.session));
        return true;
      } catch (e) { return false; }
    })();
    const ok = await refreshing;
    refreshing = null;
    return ok;
  }

  async function ensureFresh(seconds) {
    if (!state.session) return false;
    const limit = (seconds || 120) * 1000;
    if (state.session.expires_at && state.session.expires_at - Date.now() < limit) {
      return refreshSession();
    }
    return true;
  }

  /** Appel REST authentifié. `path` commence par /rest/v1, /auth/v1, /storage/v1 ou /functions/v1 */
  async function api(path, options) {
    options = options || {};
    await ensureFresh(options.minTtl || 60);
    const doFetch = async (opts) => fetch(SUPABASE_URL + path, {
      method: opts.method || "GET",
      headers: authHeaders(opts.headers),
      body: opts.body === undefined ? undefined : (typeof opts.body === "string" ? opts.body : JSON.stringify(opts.body))
    });
    let res = await doFetch(options);
    if (res.status === 401 && state.session && state.session.refresh_token) {
      const ok = await refreshSession();
      if (ok) res = await doFetch(options);
    }
    const data = await readBody(res);
    if (!res.ok) throw apiError(data, res);
    return {
      data: data,
      total: (function () {
        const cr = res.headers.get("content-range");
        if (!cr) return null;
        const parts = cr.split("/");
        const n = parseInt(parts[1], 10);
        return isNaN(n) ? null : n;
      })(),
      headers: res.headers
    };
  }

  const rest = {
    select(table, query, options) {
      return api("/rest/v1/" + table + (query ? "?" + query : ""), Object.assign({
        headers: { Prefer: "count=exact" }
      }, options || {}));
    },
    rpc(fn, args) {
      return api("/rest/v1/rpc/" + fn, { method: "POST", body: args || {} });
    },
    signObject(bucket, path, ttl) {
      const encoded = path.split("/").map(encodeURIComponent).join("/");
      return api("/storage/v1/object/sign/" + bucket + "/" + encoded, {
        method: "POST",
        body: { expiresIn: ttl || SIGNED_URL_TTL }
      });
    },
    listObjects(bucket, prefix) {
      return api("/storage/v1/object/list/" + bucket, {
        method: "POST",
        body: { prefix: prefix, limit: 100, sortBy: { column: "name", order: "asc" } }
      });
    }
  };

  function qs(params) {
    return Object.keys(params)
      .filter((k) => params[k] !== undefined && params[k] !== null && params[k] !== "")
      .map((k) => encodeURIComponent(k) + "=" + encodeURIComponent(params[k]))
      .join("&");
  }
  const eq = (v) => "eq." + v;
  const ilike = (v) => "ilike.*" + String(v).replace(/[*,()]/g, " ") + "*";

  /* =====================================================================
     AUTHENTIFICATION
     ===================================================================== */
  function normalizeSession(raw) {
    const expiresIn = Number(raw.expires_in || 3600);
    return {
      access_token: raw.access_token,
      refresh_token: raw.refresh_token || (state.session && state.session.refresh_token) || null,
      expires_at: Date.now() + expiresIn * 1000,
      user: raw.user || (state.session && state.session.user) || null
    };
  }

  function showLogin(message) {
    state.session = null;
    state.profile = null;
    store.del(SESSION_KEY);
    $("#appView").classList.add("hidden");
    $("#boot").classList.add("hidden");
    $("#loginView").classList.remove("hidden");
    const box = $("#loginError");
    if (message) { box.textContent = message; box.classList.remove("hidden"); }
    else { box.classList.add("hidden"); }
    const email = $("#loginEmail");
    if (email) setTimeout(() => email.focus(), 60);
  }

  async function completeLogin(data) {
    state.session = normalizeSession(data);
    store.set(SESSION_KEY, JSON.stringify(state.session));
    const profile = await loadProfile();
    if (!profile) { showLogin("Profil introuvable pour ce compte."); return; }
    state.profile = profile;
    if (profile.role !== "admin") {
      // Ceinture et bretelles : le RLS refuse déjà tout, mais on ferme la session.
      try { await api("/auth/v1/logout", { method: "POST" }); } catch (e) { /* ignore */ }
      showLogin("Accès refusé : ce compte n'a pas le rôle administrateur.");
      return;
    }
    if (profile.blocked) {
      showLogin("Accès refusé : ce compte administrateur est suspendu.");
      return;
    }
    await enterApp();
  }

  async function loadProfile() {
    const user = state.session && state.session.user;
    const id = user && user.id;
    if (!id) return null;
    const res = await rest.select("profiles", qs({
      id: eq(id),
      select: "id,name,role,email,phone,city,blocked,created_at,last_seen"
    }));
    return (res.data && res.data[0]) || null;
  }

  async function enterApp() {
    $("#loginView").classList.add("hidden");
    $("#boot").classList.add("hidden");
    $("#appView").classList.remove("hidden");
    $("#whoami").textContent = state.profile.email || state.profile.name || "administrateur";
    $("#whoRole").textContent = "Administrateur · " + uidShort(state.profile.id);
    state.lastIdle = Date.now();
    renderNav();
    await refreshStats(true);
    route();
  }

  async function refreshStats(silent) {
    try {
      const res = await rest.rpc("admin_dashboard_stats");
      state.stats = res.data;
      renderNav();
      return state.stats;
    } catch (e) {
      if (!silent) toast(e.message, "bad", "Statistiques");
      return null;
    }
  }

  async function logout(message) {
    try { await api("/auth/v1/logout", { method: "POST" }); } catch (e) { /* la session locale suffit */ }
    showLogin(message || "");
  }

  /* Expiration et inactivité */
  function touchActivity() { state.lastIdle = Date.now(); }
  setInterval(() => {
    if (!state.session) return;
    if (Date.now() - state.lastIdle > IDLE_LIMIT_MS) {
      logout("Session fermée après 20 minutes d'inactivité.");
      return;
    }
    ensureFresh(300).then((ok) => { if (!ok) logout("Session expirée, merci de vous reconnecter."); });
  }, 60000);
  ["click", "keydown", "mousemove", "touchstart"].forEach((ev) =>
    document.addEventListener(ev, touchActivity, { passive: true }));

  /* =====================================================================
     NAVIGATION
     ===================================================================== */
  const ICONS = {
    grid: "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
    users: "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M9 7a4 4 0 1 0 0 8 4 4 0 0 0 0-8zM22 21v-2a4 4 0 0 0-3-3.87",
    shield: "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z",
    route: "M4 19h4a4 4 0 0 0 4-4V9a4 4 0 0 1 4-4h4M18 2l3 3-3 3M6 16l-3 3 3 3",
    card: "M2 7h20v12H2zM2 11h20",
    percent: "M19 5L5 19M7.5 5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0zM21.5 17a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z",
    star: "M12 3l2.9 5.9 6.5.9-4.7 4.6 1.1 6.5L12 17.8 6.2 20.9l1.1-6.5L2.6 9.8l6.5-.9z",
    sliders: "M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6",
    book: "M4 19.5A2.5 2.5 0 0 1 6.5 17H20M4 19.5V4.5A2.5 2.5 0 0 1 6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5z"
  };
  function icon(name) {
    return '<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="' + (ICONS[name] || ICONS.grid) + '"/></svg>';
  }

  function renderNav() {
    const nav = $("#nav");
    const activeId = state.route.replace("#/", "").split("?")[0];
    let html = "";
    let group = "";
    state.nav.forEach((item) => {
      const g = ["settings", "journal"].indexOf(item.id) >= 0 ? "Système" : "Pilotage";
      if (g !== group) { html += '<div class="nav-group">' + g + "</div>"; group = g; }
      const waiting = item.badge === "kyc" && state.stats && state.stats.technicians ? state.stats.technicians.kyc_waiting : 0;
      html += '<button type="button" class="nav-item' + (item.id === activeId ? " active" : "") + '" data-route="#/' + item.id + '">' +
        icon(item.icon) + "<span>" + esc(item.label) + "</span>" +
        (waiting ? '<span class="count">' + waiting + "</span>" : "") + "</button>";
    });
    nav.innerHTML = html;
    $$(".nav-item", nav).forEach((btn) => {
      btn.onclick = () => { window.location.hash = btn.getAttribute("data-route"); };
    });
  }

  const TITLES = {
    overview: ["Tableau de bord", "Vue d'ensemble calculée en direct depuis Supabase."],
    users: ["Utilisateurs", "Clients et techniciens, recherche et suspension."],
    kyc: ["Vérifications KYC", "Dossiers d'identité — documents privés, accès temporaire."],
    missions: ["Missions", "Suivi des interventions et de leur historique."],
    payments: ["Paiements", "Transactions SasPay et espèces, statuts vérifiés côté serveur."],
    commissions: ["Commissions", "Commissions générées, dues, réglées et litiges."],
    subscriptions: ["Abonnements & mise en avant", "Premium, boost et droits achetés."],
    settings: ["Paramètres", "Réglages de monétisation et administrateurs autorisés."],
    journal: ["Journal d'administration", "Historique horodaté des décisions sensibles."]
  };

  function route() {
    const hash = window.location.hash || "#/overview";
    state.route = hash;
    const key = hash.replace("#/", "").split("?")[0];
    const meta = TITLES[key] || TITLES.overview;
    $("#pageTitle").textContent = meta[0];
    $("#pageSub").textContent = meta[1];
    renderNav();
    const view = $("#view");
    view.innerHTML = '<div class="card"><div class="empty">Chargement…</div></div>';
    const fn = VIEWS[key] || VIEWS.overview;
    Promise.resolve()
      .then(() => fn(view))
      .catch((err) => { renderError(view, err); });
  }

  function renderError(container, err) {
    const message = (err && err.message) || "Erreur inconnue";
    container.innerHTML =
      '<div class="card"><div class="empty"><b>Impossible de charger cette page</b>' + esc(message) +
      '<div style="margin-top:14px"><button class="btn btn-ghost" type="button" id="retryBtn">Réessayer</button></div></div></div>';
    const b = $("#retryBtn", container);
    if (b) b.onclick = () => route();
    if (err && err.status === 401) logout("Session expirée.");
  }

  function emptyState(title, text) {
    return '<div class="empty"><b>' + esc(title) + "</b>" + esc(text || "") + "</div>";
  }

  function tableWrap(headers, rowsHtml, opts) {
    opts = opts || {};
    if (!rowsHtml) return emptyState(opts.emptyTitle || "Aucune donnée", opts.emptyText || "");
    return '<div class="table-wrap"><table class="table"><thead><tr>' +
      headers.map((h) => '<th class="' + (h.align || "") + '">' + esc(h.label || h) + "</th>").join("") +
      "</tr></thead><tbody>" + rowsHtml + "</tbody></table></div>";
  }

  function pager(total, page, perPage, onMove) {
    const pages = Math.max(1, Math.ceil((total || 0) / perPage));
    const el = document.createElement("div");
    el.className = "flex flex-wrap";
    el.style.cssText = "justify-content:space-between;padding:10px 14px;border-top:1px solid var(--border)";
    el.innerHTML = '<div class="small muted">' + nfmt(total || 0) + " résultat(s) · page " + (page + 1) + " / " + pages + "</div>";
    const btns = document.createElement("div");
    btns.className = "flex";
    const prev = document.createElement("button");
    prev.className = "btn btn-ghost btn-sm"; prev.type = "button"; prev.textContent = "‹ Précédent"; prev.disabled = page <= 0;
    const next = document.createElement("button");
    next.className = "btn btn-ghost btn-sm"; next.type = "button"; next.textContent = "Suivant ›"; next.disabled = page + 1 >= pages;
    prev.onclick = () => onMove(page - 1);
    next.onclick = () => onMove(page + 1);
    btns.appendChild(prev); btns.appendChild(next);
    el.appendChild(btns);
    return el;
  }

  async function profilesMap(ids) {
    const unique = Array.from(new Set((ids || []).filter(Boolean)));
    if (!unique.length) return {};
    const res = await rest.select("profiles", qs({
      id: "in.(" + unique.join(",") + ")",
      select: "id,name,role,email,phone,blocked"
    }));
    const map = {};
    (res.data || []).forEach((p) => { map[p.id] = p; });
    return map;
  }


  /* =====================================================================
     VUE — TABLEAU DE BORD (statistiques réelles)
     ===================================================================== */
  const VIEWS = {};

  function statCard(label, value, hint, tone, cls) {
    return '<div class="card stat ' + (tone || "") + '">' +
      '<div class="label">' + esc(label) + "</div>" +
      '<div class="value ' + (cls || "") + '">' + value + "</div>" +
      (hint ? '<div class="hint">' + hint + "</div>" : "") + "</div>";
  }

  VIEWS.overview = async function (view) {
    const stats = await refreshStats();
    if (!stats) throw new Error("Statistiques indisponibles.");
    const u = stats.users, t = stats.technicians, m = stats.missions, p = stats.payments, c = stats.commissions, l = stats.ledger, e = stats.entitlements;

    let html = "";
    html += '<div class="cards">';
    html += statCard("Clients", nfmt(u.clients), nfmt(u.users_total) + " comptes au total", "accent");
    html += statCard("Techniciens", nfmt(t.total), nfmt(t.verified) + " vérifiés · " + nfmt(t.available) + " disponibles", "accent");
    html += statCard("KYC en attente", nfmt(t.kyc_waiting), nfmt(t.kyc_incomplete) + " dossier(s) incomplet(s)", "warn");
    html += statCard("Comptes suspendus", nfmt(u.blocked), "Blocage administrateur", u.blocked ? "bad" : "");
    html += "</div>";

    html += '<div class="section-title"><h2>Missions</h2><div class="line"></div></div><div class="cards">';
    html += statCard("Missions", nfmt(m.total), "Toutes périodes");
    html += statCard("En cours", nfmt(m.in_progress), "En attente, acceptées, en route, en cours", "accent");
    html += statCard("Terminées", nfmt(m.completed), money(m.volume_completed) + " de volume", "ok");
    html += statCard("Annulées", nfmt(m.cancelled), nfmt(m.refused) + " refusée(s)", "bad");
    html += "</div>";

    html += '<div class="section-title"><h2>Paiements & commissions</h2><div class="line"></div></div><div class="cards">';
    html += statCard("Volume encaissé (SasPay)", money(p.volume_success), nfmt(p.success) + " paiement(s) confirmé(s)", "ok", "sm");
    html += statCard("Commissions générées", money(m.commission_generated), money(m.commission_collected) + " déjà réglées", "accent", "sm");
    html += statCard("Paiements en attente", nfmt(p.pending), nfmt(p.failed) + " échoué(s) · " + nfmt(p.cancelled) + " annulé(s)", "warn");
    html += statCard("Revenus services payants", money(p.revenue_paid_services), "Abonnements + mises en avant", "ok", "sm");
    html += "</div>";

    html += '<div class="section-title"><h2>Détail financier</h2><div class="line"></div></div>';
    html += '<div class="grid-2">';
    html += '<div class="card"><div class="card-head"><h3>Journal financier (append-only)</h3></div><div class="card-body">' +
      '<dl class="kv">' +
      "<dt>Écritures</dt><dd>" + nfmt(l.entries) + "</dd>" +
      "<dt>Montant brut</dt><dd>" + money(l.gross_total) + "</dd>" +
      "<dt>Commissions</dt><dd>" + money(l.commission_total) + "</dd>" +
      "<dt>Net techniciens</dt><dd>" + money(l.net_total) + "</dd>" +
      "</dl>" +
      '<div class="small muted" style="margin-top:10px">Chiffres lus dans <span class="mono">financial_ledger</span>, table en écriture seule (aucune modification possible).</div>' +
      "</div></div>";
    html += '<div class="card"><div class="card-head"><h3>Créances & droits</h3></div><div class="card-body">' +
      '<dl class="kv">' +
      "<dt>Commission due</dt><dd>" + money(c.commission_due_total) + "</dd>" +
      "<dt>Gains techniciens</dt><dd>" + money(c.technician_earnings_total) + "</dd>" +
      "<dt>Abonnements actifs</dt><dd>" + nfmt(e.subs_active) + " · " + nfmt(e.subs_expired) + " expiré(s)</dd>" +
      "<dt>Mises en avant actives</dt><dd>" + nfmt(e.boosts_active) + "</dd>" +
      "<dt>Techniciens Premium</dt><dd>" + nfmt(t.premium_active) + "</dd>" +
      "</dl></div></div>";
    html += "</div>";

    html += '<div class="section-title"><h2>Activité récente</h2><div class="line"></div></div><div class="grid-2">';
    html += '<div class="card pad0"><div class="card-head"><h3>Dernières missions</h3><div class="grow"></div><button class="btn btn-ghost btn-sm" type="button" data-go="#/missions">Tout voir</button></div><div id="ovMissions">' + emptyState("Chargement…") + "</div></div>";
    html += '<div class="card pad0"><div class="card-head"><h3>Derniers paiements</h3><div class="grow"></div><button class="btn btn-ghost btn-sm" type="button" data-go="#/payments">Tout voir</button></div><div id="ovPayments">' + emptyState("Chargement…") + "</div></div>";
    html += "</div>";

    html += '<div class="card pad0" style="margin-top:14px"><div class="card-head"><h3>Dernières actions administratives</h3><div class="grow"></div><button class="btn btn-ghost btn-sm" type="button" data-go="#/journal">Journal complet</button></div><div id="ovActions">' + emptyState("Chargement…") + "</div></div>";

    html += '<div class="card" style="margin-top:14px"><div class="card-head"><h3>Cohérence des compteurs historiques</h3></div><div class="card-body">' +
      '<div class="notice warn"><b>Écart détecté à l\'audit :</b> la table <span class="mono">stats</span> est un compteur dénormalisé qui n\'est pas décrémenté lors des suppressions de compte. ' +
      "Les chiffres ci-dessus sont donc recalculés à la source. Le compteur historique peut être recalé manuellement (action journalisée).</div>" +
      '<div class="flex" style="margin-top:12px;flex-wrap:wrap"><span class="chip">profiles réels : ' + nfmt(u.users_total) + '</span>' +
      '<button class="btn btn-ghost btn-sm" type="button" id="syncStatsBtn">Recaler stats.users_count</button></div></div></div>';

    view.innerHTML = html;
    $$("[data-go]", view).forEach((b) => { b.onclick = () => { window.location.hash = b.getAttribute("data-go"); }; });

    const btn = $("#syncStatsBtn", view);
    if (btn) btn.onclick = async () => {
      const ok = await modal({
        title: "Recaler le compteur historique ?",
        message: "Cette action ne modifie aucune donnée métier : elle réécrit les 4 compteurs de la table stats à partir des tables sources, et l'opération est journalisée.",
        confirmLabel: "Recaler"
      });
      if (!ok) return;
      btn.disabled = true;
      try {
        const res = await rest.rpc("admin_refresh_stats");
        toast("Compteurs recalés : " + nfmt(res.data.users_count) + " comptes.", "ok");
        route();
      } catch (e) { toast(e.message, "bad"); btn.disabled = false; }
    };

    loadOverviewLists();
  };

  async function loadOverviewLists() {
    try {
      const res = await rest.select("missions", qs({
        select: "id,client_name,technician_name,service_type,status,payment_status,agreed_price,indicative_price,created_at",
        order: "created_at.desc", limit: 6
      }));
      const box = $("#ovMissions");
      if (box) {
        box.innerHTML = (res.data && res.data.length)
          ? tableWrap(["Date", "Client","Technicien", "Statut", { label: "Montant", align: "right" }],
              res.data.map((m) => "<tr class=\"clickable\" data-mission=\"" + esc(m.id) + "\"><td class=\"nowrap small\">" + esc(dshort(m.created_at)) +
                "</td><td>" + esc(m.client_name || "—") + '</td><td>' + esc(m.technician_name || "—") +
                "</td><td>" + badgeFor("mission", m.status) + '</td><td class="right nowrap">' + money(m.agreed_price || m.indicative_price) + "</td></tr>").join(""))
          : emptyState("Aucune mission", "Les missions créées depuis l'application mobile apparaîtront ici.");
        $$("[data-mission]", box).forEach((tr) => { tr.onclick = () => openMissionDrawer(tr.getAttribute("data-mission")); });
      }
    } catch (e) { const b = $("#ovMissions"); if (b) b.innerHTML = emptyState("Erreur", e.message); }

    try {
      const res = await rest.select("payments", qs({
        select: "id,type,amount,status,created_at,uid",
        order: "created_at.desc", limit: 6
      }));
      const box = $("#ovPayments");
      if (box) {
        box.innerHTML = (res.data && res.data.length)
          ? tableWrap(["Date", "Type", "Statut", { label: "Montant", align: "right" }],
              res.data.map((p) => "<tr class=\"clickable\" data-payment=\"" + esc(p.id) + "\"><td class=\"nowrap small\">" + esc(dshort(p.created_at)) +
                "</td><td>" + badgeFor("payType", p.type) + "</td><td>" + badgeFor("payment", String(p.status || "").toUpperCase()) +
                '</td><td class="right nowrap">' + money(p.amount) + "</td></tr>").join(""))
          : emptyState("Aucun paiement", "Aucune transaction SasPay ou espèces enregistrée.");
        $$("[data-payment]", box).forEach((tr) => { tr.onclick = () => openPaymentDrawer(tr.getAttribute("data-payment")); });
      }
    } catch (e) { const b = $("#ovPayments"); if (b) b.innerHTML = emptyState("Erreur", e.message); }

    try {
      const res = await rest.select("admin_actions", qs({
        select: "id,action,target_type,target_id,actor_email,note,created_at",
        order: "created_at.desc", limit: 6
      }));
      const box = $("#ovActions");
      if (box) {
        box.innerHTML = (res.data && res.data.length)
          ? tableWrap(["Quand", "Action", "Cible", "Administrateur"],
              res.data.map((a) => "<tr><td class=\"nowrap small\">" + esc(dt(a.created_at)) + "</td><td><b>" + esc(a.action) +
                "</b>" + (a.note ? '<div class="small muted">' + esc(a.note) + "</div>" : "") + "</td><td class=\"small\">" +
                esc((a.target_type || "—") + " " + uidShort(a.target_id)) + "</td><td class=\"small\">" + esc(a.actor_email || "—") + "</td></tr>").join(""))
          : emptyState("Journal vide", "Les décisions (KYC, réglages, suspensions) seront enregistrées ici automatiquement.");
      }
    } catch (e) { const b = $("#ovActions"); if (b) b.innerHTML = emptyState("Erreur", e.message); }
  }


  /* =====================================================================
     VUE — UTILISATEURS
     ===================================================================== */
  const usersUi = { q: "", role: "", state: "", page: 0, per: 25 };

  VIEWS.users = async function (view) {
    view.innerHTML =
      '<div class="card"><div class="card-head">' +
        '<div class="filters">' +
          '<input class="input input-sm search" id="uSearch" placeholder="Rechercher un nom, e-mail, téléphone…" value="' + esc(usersUi.q) + '" />' +
          '<select class="select select-sm" id="uRole">' +
            '<option value="">Tous les rôles</option>' +
            '<option value="client">Clients</option>' +
            '<option value="technician">Techniciens</option>' +
            '<option value="admin">Administrateurs</option>' +
          "</select>" +
          '<select class="select select-sm" id="uState">' +
            '<option value="">Tous les états</option>' +
            '<option value="active">Actifs</option>' +
            '<option value="blocked">Suspendus</option>' +
            '<option value="tech_verified">Techniciens vérifiés</option>' +
            '<option value="tech_pending">KYC en attente</option>' +
          "</select>" +
        "</div>" +
        '<div class="grow"></div><span class="small muted" id="uCount"></span>' +
      '</div><div id="uTable"></div></div>';

    $("#uRole").value = usersUi.role;
    $("#uState").value = usersUi.state;
    $("#uSearch").oninput = debounce(() => { usersUi.q = $("#uSearch").value.trim(); usersUi.page = 0; loadUsers(); }, 320);
    $("#uRole").onchange = () => { usersUi.role = $("#uRole").value; usersUi.page = 0; loadUsers(); };
    $("#uState").onchange = () => { usersUi.state = $("#uState").value; usersUi.page = 0; loadUsers(); };

    await loadUsers();
  };

  async function loadUsers() {
    const box = $("#uTable");
    if (!box) return;
    box.innerHTML = emptyState("Chargement…");
    const filters = [];
    if (usersUi.q) filters.push("or=(name.ilike.*" + sanitizeTerm(usersUi.q) + "*,email.ilike.*" + sanitizeTerm(usersUi.q) + "*,phone.ilike.*" + sanitizeTerm(usersUi.q) + "*)");
    if (usersUi.role) filters.push("role=" + eq(usersUi.role));
    if (usersUi.state === "blocked") filters.push("blocked=is.true");
    if (usersUi.state === "active") filters.push("blocked=is.false");

    const query = [
      "select=id,name,role,email,phone,city,blocked,created_at,last_seen,deleted_at",
      "order=created_at.desc",
      "limit=" + usersUi.per,
      "offset=" + usersUi.page * usersUi.per
    ].concat(filters).join("&");

    try {
      const res = await rest.select("profiles", query);
      let rows = res.data || [];
      const total = res.total === null ? rows.length : res.total;

      // Filtres « technicien » : on joint les techniciens des lignes affichées.
      let techMap = {};
      if (rows.some((r) => r.role === "technician") || usersUi.state.indexOf("tech_") === 0) {
        const ids = rows.filter((r) => r.role === "technician").map((r) => r.id);
        if (ids.length) {
          const techRes = await rest.select("technicians", qs({
            id: "in.(" + ids.join(",") + ")",
            select: "id,verified,verification_status,available,rating,review_count,indicative_price,premium_until,featured_until"
          }));
          (techRes.data || []).forEach((t) => { techMap[t.id] = t; });
        }
      }
      if (usersUi.state === "tech_verified") rows = rows.filter((r) => techMap[r.id] && techMap[r.id].verified);
      if (usersUi.state === "tech_pending") rows = rows.filter((r) => techMap[r.id] && ["pending", "under_review", "incomplete"].indexOf(techMap[r.id].verification_status) >= 0);

      $("#uCount").textContent = nfmt(total) + " compte(s)";
      const rowsHtml = rows.map((u) => {
        const t = techMap[u.id];
        return '<tr class="clickable" data-user="' + esc(u.id) + '">' +
          "<td><b>" + esc(u.name || "Sans nom") + "</b>" +
            '<div class="small muted">' + esc(u.email || "—") + "</div></td>" +
          "<td>" + badgeFor("role", u.role) + "</td>" +
          "<td>" + (t ? badgeFor("verification", t.verification_status) : '<span class="muted small">—</span>') + "</td>" +
          '<td class="small nowrap">' + esc(u.city || "—") + "</td>" +
          "<td>" + (u.blocked ? '<span class="badge badge-bad">Suspendu</span>' : '<span class="badge badge-ok">Actif</span>') + "</td>" +
          '<td class="small nowrap muted">' + esc(dshort(u.created_at)) + "</td>" +
          '<td class="small nowrap muted">' + esc(rel(u.last_seen)) + "</td>" +
          "</tr>";
      }).join("");

      box.innerHTML = rowsHtml
        ? tableWrap(["Utilisateur", "Rôle", "Vérification", "Ville", "État", "Inscription", "Vu"], rowsHtml,
            { emptyTitle: "Aucun compte" })
        : emptyState("Aucun compte ne correspond", "Modifiez la recherche ou les filtres.");

      box.appendChild(pager(total, usersUi.page, usersUi.per, (p) => { usersUi.page = p; loadUsers(); }));
      $$("[data-user]", box).forEach((tr) => { tr.onclick = () => openUserDrawer(tr.getAttribute("data-user")); });
    } catch (e) {
      box.innerHTML = emptyState("Erreur de chargement", e.message);
    }
  }

  function sanitizeTerm(v) {
    return String(v).replace(/[,()*%]/g, " ").trim();
  }

  /* ------------------- tiroir : profil utilisateur ------------------- */
  async function openUserDrawer(userId) {
    const root = $("#overlayRoot");
    root.innerHTML = '<div class="drawer-backdrop"></div><aside class="drawer"><div class="drawer-head"><div><h2>Profil</h2><div class="sub">Chargement…</div></div><button class="close-x" type="button">×</button></div><div class="drawer-body">' + emptyState("Chargement…") + "</div></aside>";
    const close = () => closeOverlay();
    $(".drawer-backdrop", root).onclick = close;
    $(".close-x", root).onclick = close;

    try {
      const base = await rest.select("profiles", qs({
        id: eq(userId),
        select: "id,name,role,email,phone,city,photo_url,blocked,created_at,last_seen,deleted_at,cgu_version_accepted,cgu_accepted_at"
      }));
      const p = (base.data || [])[0];
      if (!p) throw new Error("Compte introuvable ou non visible avec vos droits.");

      let tech = null, priv = null, kycHistory = [], entitlements = [], pmissions = [], ledger = [];
      if (p.role === "technician") {
        const [tRes, pvRes, kRes, eRes] = await Promise.all([
          rest.select("technicians", qs({ id: eq(p.id), select: "id,name,services,bio,city,rating,review_count,indicative_price,available,verified,verification_status,rejection_note,zone_radius_km,premium_until,featured_until,created_at,kyc_reviewed_at,kyc_reviewed_by" })),
          rest.select("technician_private", qs({ id: eq(p.id), select: "id,total_earnings,commission_due,commission_rate,payout_phone,payout_network,kyc_submitted_at,kyc_document_type,kyc_front_updated_at,kyc_back_updated_at,id_document_front_path,id_document_back_path" })),
          rest.select("kyc_reviews", qs({ technician_id: eq(p.id), select: "id,action,note,document_type,front_path,back_path,admin_id,created_at", order: "created_at.desc", limit: 30 })),
          rest.select("technician_entitlements", qs({ technician_id: eq(p.id), select: "id,kind,source,amount,days,starts_at,expires_at,status,created_at", order: "created_at.desc", limit: 20 }))
        ]);
        tech = (tRes.data || [])[0] || null;
        priv = (pvRes.data || [])[0] || null;
        kycHistory = kRes.data || [];
        entitlements = eRes.data || [];
      }

      const mRes = await rest.select("missions", qs({
        select: "id,service_type,status,payment_status,agreed_price,indicative_price,client_name,technician_name,created_at",
        or: p.role === "technician" ? "(technician_id.eq." + p.id + ")" : "(client_id.eq." + p.id + ")",
        order: "created_at.desc", limit: 12
      }));
      pmissions = mRes.data || [];

      if (p.role === "technician" || p.role === "client") {
        const lRes = await rest.select("financial_ledger", qs({
          select: "id,event_type,gross_amount,commission_delta,net_amount,balance_after,note,created_at",
          or: p.role === "technician" ? "(technician_id.eq." + p.id + ")" : "(client_id.eq." + p.id + ")",
          order: "created_at.desc", limit: 12
        }));
        ledger = lRes.data || [];
      }

      const isSelf = state.profile && state.profile.id === p.id;
      const pendingKyc = tech && ["pending", "under_review", "incomplete", "not_submitted"].indexOf(tech.verification_status) >= 0;

      let body = "";
      body += '<div class="card"><div class="card-body">';
      body += '<div class="flex" style="gap:14px;align-items:flex-start">';
      body += '<div style="width:52px;height:52px;border-radius:14px;background:var(--night);color:#fff;display:grid;place-items:center;font-weight:800;font-size:18px">' + esc((p.name || "?").slice(0, 2).toUpperCase()) + "</div>";
      body += '<div class="col grow"><div class="flex" style="gap:8px;flex-wrap:wrap"><b style="font-size:15px">' + esc(p.name || "Sans nom") + "</b>" + badgeFor("role", p.role) +
              (p.blocked ? '<span class="badge badge-bad">Suspendu</span>' : "") + (isSelf ? '<span class="badge badge-info">Vous</span>' : "") + "</div>" +
              '<div class="small muted">' + esc(p.email || "—") + " · " + esc(p.phone || "—") + "</div></div></div>";
      body += '<hr class="sep" />';
      body += '<dl class="kv">' +
        "<dt>Identifiant</dt><dd class=\"mono\">" + esc(p.id) + "</dd>" +
        "<dt>Ville</dt><dd>" + esc(p.city || "—") + "</dd>" +
        "<dt>Inscription</dt><dd>" + esc(dt(p.created_at)) + "</dd>" +
        "<dt>Dernière activité</dt><dd>" + esc(rel(p.last_seen)) + "</dd>" +
        "<dt>CGU acceptées</dt><dd>" + esc(p.cgu_version_accepted || "—") + (p.cgu_accepted_at ? ' <span class="small muted">(' + esc(dshort(p.cgu_accepted_at)) + ")</span>" : "") + "</dd>" +
        (p.deleted_at ? "<dt>Suppression demandée</dt><dd>" + esc(dt(p.deleted_at)) + "</dd>" : "") +
        "</dl>";
      body += '<div class="notice small" style="margin-top:12px">Aucun mot de passe, hash ou secret d\'authentification n\'est accessible ni affiché ici : ces données ne quittent jamais l\'infrastructure d\'authentification Supabase.</div>';
      body += "</div></div>";

      if (tech) {
        body += '<div class="card"><div class="card-head"><h3>Dossier technicien</h3><div class="grow"></div>' + badgeFor("verification", tech.verification_status) + "</div><div class=\"card-body\">";
        body += '<dl class="kv">' +
          "<dt>Vérifié</dt><dd>" + (tech.verified ? "Oui" : "Non") + "</dd>" +
          "<dt>Disponible</dt><dd>" + (tech.available ? "Oui" : "Non") + "</dd>" +
          "<dt>Note</dt><dd>" + (tech.rating ? esc(tech.rating) + " / 5 (" + nfmt(tech.review_count) + " avis)" : "Aucun avis") + "</dd>" +
          "<dt>Tarif indicatif</dt><dd>" + money(tech.indicative_price) + "</dd>" +
          "<dt>Services</dt><dd>" + ((tech.services || []).map((s) => '<span class="chip">' + esc(s) + "</span>").join(" ") || "—") + "</dd>" +
          "<dt>Zone</dt><dd>" + esc(tech.zone_radius_km || 0) + " km autour de " + esc(tech.city || "—") + "</dd>" +
          "<dt>Premium jusqu'au</dt><dd>" + esc(tech.premium_until ? dt(tech.premium_until) : "—") + "</dd>" +
          "<dt>Mis en avant jusqu'au</dt><dd>" + esc(tech.featured_until ? dt(tech.featured_until) : "—") + "</dd>" +
          (tech.rejection_note ? "<dt>Dernier motif</dt><dd>" + esc(tech.rejection_note) + "</dd>" : "") +
          "</dl>";
        if (priv) {
          body += '<hr class="sep" /><dl class="kv">' +
            "<dt>Commission due</dt><dd>" + money(priv.commission_due) + "</dd>" +
            "<dt>Taux appliqué</dt><dd>" + pct(priv.commission_rate) + "</dd>" +
            "<dt>Gains cumulés</dt><dd>" + money(priv.total_earnings) + "</dd>" +
            "<dt>Versement</dt><dd>" + esc((priv.payout_network || "—") + " " + (priv.payout_phone || "")) + "</dd>" +
            "<dt>Type de pièce</dt><dd>" + esc(priv.kyc_document_type || "—") + "</dd>" +
            "<dt>Dossier soumis</dt><dd>" + esc(priv.kyc_submitted_at ? dt(priv.kyc_submitted_at) : "Jamais") + "</dd>" +
            "</dl>";
        }
        body += '<div class="flex" style="margin-top:14px;flex-wrap:wrap">' +
          '<button class="btn btn-ghost btn-sm" type="button" id="openKycBtn">Ouvrir le dossier KYC</button>' +
          (pendingKyc && !isSelf ? '<button class="btn btn-sm" type="button" id="startKycBtn"' + (tech.verification_status === "pending" ? "" : " disabled") + '>Marquer « en cours d\'examen »</button>' : "") +
          "</div>";
        body += "</div></div>";
      }

      body += '<div class="card pad0"><div class="card-head"><h3>Missions (' + pmissions.length + ")</h3></div>" +
        (pmissions.length ? tableWrap(["Date", "Service", "Statut", "Paiement", { label: "Montant", align: "right" }],
          pmissions.map((m) => '<tr class="clickable" data-m="' + esc(m.id) + '"><td class="small nowrap">' + esc(dshort(m.created_at)) + "</td><td>" + esc(m.service_type || "—") +
            "</td><td>" + badgeFor("mission", m.status) + "</td><td>" + badgeFor("payStatus", m.payment_status) +
            '</td><td class="right nowrap">' + money(m.agreed_price || m.indicative_price) + "</td></tr>").join(""))
          : emptyState("Aucune mission")) + "</div>";

      if (ledger.length) {
        body += '<div class="card pad0"><div class="card-head"><h3>Journal financier</h3></div>' +
          tableWrap(["Date", "Événement", { label: "Brut", align: "right" }, { label: "Commission", align: "right" }, { label: "Net", align: "right" }],
            ledger.map((l) => '<tr><td class="small nowrap">' + esc(dshort(l.created_at)) + "</td><td>" + esc(l.event_type) +
              '</td><td class="right nowrap">' + money(l.gross_amount) + '</td><td class="right nowrap">' + money(l.commission_delta) +
              '</td><td class="right nowrap">' + money(l.net_amount) + "</td></tr>").join("")) + "</div>";
      }

      if (entitlements.length) {
        body += '<div class="card pad0"><div class="card-head"><h3>Droits achetés</h3></div>' +
          tableWrap(["Achat", "Type", "Source", "Début", "Fin", "Statut"],
            entitlements.map((e) => '<tr><td class="small nowrap">' + esc(dshort(e.created_at)) + "</td><td>" + esc(e.kind) + "</td><td class=\"small\">" + esc(e.source) +
              "</td><td class=\"small nowrap\">" + esc(dshort(e.starts_at)) + "</td><td class=\"small nowrap\">" + esc(dshort(e.expires_at)) +
              '</td><td><span class="badge badge-' + (e.status === "active" ? "ok" : e.status === "revoked" ? "bad" : "neutral") + '">' + esc(e.status) + "</span></td></tr>").join("")) + "</div>";
      }

      if (kycHistory.length) {
        body += '<div class="card"><div class="card-head"><h3>Historique des décisions KYC</h3></div><div class="card-body"><ul class="timeline">' +
          kycHistory.map((k) => '<li class="' + (k.action === "approved" ? "hot" : "") + '"><div class="when">' + esc(dt(k.created_at)) + "</div>" +
            '<div class="what">' + esc(k.action) + "</div>" +
            (k.note ? '<div class="small">' + esc(k.note) + "</div>" : "") +
            '<div class="small muted">par ' + esc(uidShort(k.admin_id)) + "</div></li>").join("") + "</ul></div></div>";
      }

      const drawer = $(".drawer", root);
      $(".drawer-head .sub", root).innerHTML = esc(p.email || p.id);
      $(".drawer-body", root).innerHTML = body;

      const foot = document.createElement("div");
      foot.className = "drawer-foot";
      if (!isSelf) {
        const blockBtn = document.createElement("button");
        blockBtn.className = "btn btn-sm " + (p.blocked ? "btn-ok" : "btn-danger");
        blockBtn.type = "button";
        blockBtn.textContent = p.blocked ? "Réactiver le compte" : "Suspendre le compte";
        blockBtn.onclick = () => toggleUserBlock(p, drawer, blockBtn);
        foot.appendChild(blockBtn);

        const roleBtn = document.createElement("button");
        roleBtn.className = "btn btn-ghost btn-sm";
        roleBtn.type = "button";
        roleBtn.textContent = p.role === "technician" ? "Passer en client" : "Passer en technicien";
        roleBtn.disabled = p.role === "admin";
        roleBtn.title = p.role === "admin" ? "Le rôle administrateur se gère dans Paramètres." : "";
        roleBtn.onclick = () => changeUserRole(p, drawer);
        foot.appendChild(roleBtn);
      } else {
        const note = document.createElement("span");
        note.className = "small muted";
        note.textContent = "Aucune action sur votre propre compte (protection anti-escalade).";
        foot.appendChild(note);
      }
      drawer.appendChild(foot);

      const kb = $("#openKycBtn", drawer);
      if (kb) kb.onclick = () => { closeOverlay(); window.location.hash = "#/kyc?id=" + p.id; };
      const sk = $("#startKycBtn", drawer);
      if (sk) sk.onclick = async () => {
        sk.disabled = true;
        try {
          await rest.rpc("start_kyc_review", { p_uid: p.id });
          toast("Dossier marqué en cours d'examen.", "ok");
          closeOverlay();
          openUserDrawer(userId);
        } catch (e) { toast(e.message, "bad"); sk.disabled = false; }
      };
      $$("[data-m]", drawer).forEach((tr) => {
        tr.onclick = () => { closeOverlay(); openMissionDrawer(tr.getAttribute("data-m")); };
      });
    } catch (e) {
      $(".drawer-body", root).innerHTML = emptyState("Erreur", e.message);
    }
  }

  async function toggleUserBlock(profile, drawer, btn) {
    const suspending = !profile.blocked;
    const reason = await modal({
      title: suspending ? "Suspendre " + (profile.name || "ce compte") + " ?" : "Réactiver " + (profile.name || "ce compte") + " ?",
      message: suspending
        ? "Le compte ne pourra plus se connecter utilement (profils bloqués exclus du RLS), ses disponibilités technicien sont désactivées et une notification lui est envoyée. L'action est journalisée."
        : "Le compte retrouve un accès normal. L'action est journalisée.",
      field: suspending ? { label: "Motif de la suspension (obligatoire, 5 caractères minimum)", multiline: true, placeholder: "Ex. : comportement frauduleux signalé par un client" } : null,
      confirmLabel: suspending ? "Suspendre" : "Réactiver",
      danger: suspending
    });
    if (reason === null) return;
    if (suspending && reason.length < 5) { toast("Le motif doit contenir au moins 5 caractères.", "bad"); return; }
    btn.disabled = true;
    try {
      await rest.rpc("admin_suspend_user", { p_uid: profile.id, p_blocked: suspending, p_reason: reason || null });
      toast(suspending ? "Compte suspendu." : "Compte réactivé.", "ok");
      closeOverlay();
      await refreshStats(true);
      if (state.route.indexOf("users") >= 0) loadUsers();
      if (state.route.indexOf("overview") >= 0) route();
    } catch (e) { toast(e.message, "bad"); btn.disabled = false; }
  }

  async function changeUserRole(profile, drawer) {
    const target = profile.role === "technician" ? "client" : "technician";
    const reason = await modal({
      title: "Changer le rôle de " + (profile.name || "ce compte") + " ?",
      message: target === "technician"
        ? "Un dossier technicien vide sera créé (vérification à effectuer ensuite). Aucune donnée existante n'est supprimée."
        : "Le compte devient client. La conversion est refusée si une commission reste due ou si des missions sont en cours.",
      field: { label: "Motif (facultatif)", placeholder: "Ex. : requalification manuelle" },
      confirmLabel: "Changer le rôle"
    });
    if (reason === null) return;
    try {
      await rest.rpc("admin_set_role", { p_uid: profile.id, p_role: target, p_reason: reason || null });
      toast("Rôle mis à jour.", "ok");
      closeOverlay();
      await refreshStats(true);
      loadUsers();
    } catch (e) { toast(e.message, "bad"); }
  }


  /* =====================================================================
     VUE — VÉRIFICATIONS KYC
     Documents : bucket privé `kyc`, objets `<uid>/…`, URL signées 5 min.
     La lecture est autorisée par la politique storage « kyc_read »
     (dossier de l'utilisateur OU is_admin()). Rien n'est rendu public.
     ===================================================================== */
  const kycUi = { filter: "waiting", q: "" };

  VIEWS.kyc = async function (view) {
    const focusId = (window.location.hash.split("id=")[1] || "").trim();
    view.innerHTML =
      '<div class="card"><div class="card-head"><div class="filters">' +
        '<select class="select select-sm" id="kFilter">' +
          '<option value="waiting">À traiter (en attente / en examen)</option>' +
          '<option value="incomplete">Dossiers incomplets</option>' +
          '<option value="approved">Validés</option>' +
          '<option value="rejected">Refusés / à re-soumettre</option>' +
          '<option value="all">Tous les techniciens</option>' +
        "</select>" +
        '<input class="input input-sm search" id="kSearch" placeholder="Rechercher un technicien…" />' +
      "</div><div class=\"grow\"></div><span class=\"small muted\" id=\"kCount\"></span></div><div id=\"kTable\"></div></div>" +
      '<div class="notice" style="margin-top:14px"><b>Contrôle d\'accès :</b> un technicien ne peut jamais valider son propre dossier — ' +
      "la fonction <span class=\"mono\">review_kyc_dossier</span> refuse l'auto-examen et vérifie <span class=\"mono\">is_admin()</span> côté base. " +
      "Les images sont servies par des URL signées de 5 minutes, et la décision est enregistrée dans <span class=\"mono\">kyc_reviews</span> + journal d'administration.</div>";

    $("#kFilter").value = kycUi.filter;
    $("#kFilter").onchange = () => { kycUi.filter = $("#kFilter").value; loadKyc(); };
    $("#kSearch").oninput = debounce(() => { kycUi.q = $("#kSearch").value.trim(); loadKyc(); }, 300);

    await loadKyc();
    if (focusId) openKycDrawer(focusId);
  };

  async function loadKyc() {
    const box = $("#kTable");
    if (!box) return;
    box.innerHTML = emptyState("Chargement…");
    const statusByFilter = {
      waiting: ["pending", "under_review"],
      incomplete: ["incomplete"],
      approved: ["approved"],
      rejected: ["rejected", "resubmission_required"],
      all: null
    };
    const filters = ["select=id,name,city,services,verified,verification_status,available,premium_until,created_at,kyc_reviewed_at,rejection_note"];
    if (kycUi.q) filters.push("name=ilike.*" + sanitizeTerm(kycUi.q) + "*");
    filters.push("order=created_at.desc");
    filters.push("limit=200");

    try {
      const res = await rest.select("technicians", filters.join("&"));
      let rows = res.data || [];
      const wanted = statusByFilter[kycUi.filter];
      if (wanted) rows = rows.filter((r) => wanted.indexOf(r.verification_status) >= 0);

      const ids = rows.map((r) => r.id);
      let privMap = {};
      if (ids.length) {
        const pv = await rest.select("technician_private", qs({
          id: "in.(" + ids.join(",") + ")",
          select: "id,kyc_document_type,kyc_submitted_at,id_document_front_path,id_document_back_path,commission_due"
        }));
        (pv.data || []).forEach((x) => { privMap[x.id] = x; });
      }

      $("#kCount").textContent = rows.length + " dossier(s)";
      const rowsHtml = rows.map((t) => {
        const pv = privMap[t.id] || {};
        const docs = [pv.id_document_front_path, pv.id_document_back_path].filter(Boolean).length;
        return '<tr class="clickable" data-tech="' + esc(t.id) + '">' +
          "<td><b>" + esc(t.name || "—") + '</b><div class="small muted">' + esc(t.city || "") + "</div></td>" +
          "<td>" + badgeFor("verification", t.verification_status) + "</td>" +
          '<td class="small">' + esc(pv.kyc_document_type || "—") + "</td>" +
          '<td class="small nowrap">' + (docs ? '<span class="badge badge-info">' + docs + " pièce(s)</span>" : '<span class="badge badge-warn">Aucune</span>') + "</td>" +
          '<td class="small nowrap">' + esc(pv.kyc_submitted_at ? dshort(pv.kyc_submitted_at) : "—") + "</td>" +
          '<td class="small">' + (t.verified ? '<span class="badge badge-ok">Vérifié</span>' : '<span class="badge badge-neutral">Non vérifié</span>') + "</td>" +
          '<td class="right"><button class="btn btn-ghost btn-sm" type="button" data-open="' + esc(t.id) + '">Examiner</button></td>' +
          "</tr>";
      }).join("");

      box.innerHTML = rowsHtml
        ? tableWrap(["Technicien", "Statut", "Pièce", "Documents", "Soumis le", "Vérification", { label: "", align: "right" }], rowsHtml)
        : emptyState("Aucun dossier dans ce filtre", "Les nouvelles soumissions KYC de l'application apparaîtront ici automatiquement.");

      $$("[data-tech]", box).forEach((tr) => { tr.onclick = () => openKycDrawer(tr.getAttribute("data-tech")); });
      $$("[data-open]", box).forEach((b) => {
        b.onclick = (ev) => { ev.stopPropagation(); openKycDrawer(b.getAttribute("data-open")); };
      });
    } catch (e) {
      box.innerHTML = emptyState("Erreur de chargement", e.message);
    }
  }

  /**
   * L'application Flutter stocke les chemins KYC préfixés par « kyc/ »
   * (ex. « kyc/<uid>/recto.jpg ») alors que l'API Storage attend un chemin
   * relatif au bucket. On normalise sans jamais modifier la valeur en base.
   */
  function normalizeKycPath(path) {
    if (!path) return path;
    let p = String(path).trim();
    if (p.startsWith("kyc/")) p = p.slice(4);
    return p;
  }

  async function signedUrlFor(bucket, path) {
    const res = await rest.signObject(bucket, normalizeKycPath(path), SIGNED_URL_TTL);
    if (!res.data || !res.data.signedURL) throw new Error("URL signée indisponible pour ce document.");
    return SUPABASE_URL + "/storage/v1" + res.data.signedURL;
  }

  async function openKycDrawer(techId) {
    const root = $("#overlayRoot");
    root.innerHTML = '<div class="drawer-backdrop"></div><aside class="drawer"><div class="drawer-head"><div><h2>Dossier de vérification</h2><div class="sub">Chargement…</div></div><button class="close-x" type="button">×</button></div><div class="drawer-body">' + emptyState("Chargement…") + "</div></aside>";
    $(".drawer-backdrop", root).onclick = closeOverlay;
    $(".close-x", root).onclick = closeOverlay;

    try {
      const [tRes, pvRes, kRes, prRes] = await Promise.all([
        rest.select("technicians", qs({ id: eq(techId), select: "id,name,city,services,bio,indicative_price,zone_radius_km,verified,verification_status,rating,review_count,available,created_at,kyc_reviewed_at,kyc_reviewed_by,rejection_note,premium_until,featured_until" })),
        rest.select("technician_private", qs({ id: eq(techId), select: "id,kyc_document_type,kyc_submitted_at,kyc_last_modified_at,id_document_path,id_document_front_path,id_document_back_path,kyc_front_mime,kyc_front_size,kyc_back_mime,kyc_back_size,kyc_front_updated_at,kyc_back_updated_at,payout_phone,payout_network,commission_due,total_earnings" })),
        rest.select("kyc_reviews", qs({ technician_id: eq(techId), select: "id,action,note,document_type,front_path,back_path,admin_id,created_at", order: "created_at.desc", limit: 40 })),
        rest.select("profiles", qs({ id: eq(techId), select: "id,name,email,phone,city,blocked,created_at,last_seen" }))
      ]);
      const t = (tRes.data || [])[0];
      const pv = (pvRes.data || [])[0] || {};
      const history = kRes.data || [];
      const profile = (prRes.data || [])[0] || {};

      if (!t) throw new Error("Technicien introuvable.");

      const isSelf = state.profile && state.profile.id === t.id;
      const frontPath = pv.id_document_front_path || null;
      const backPath = pv.id_document_back_path || null;
      const legacyPath = pv.id_document_path || null;

      // Documents réellement présents dans le bucket privé (en complément des colonnes).
      let storageObjects = [];
      try {
        const list = await rest.listObjects("kyc", t.id + "/");
        storageObjects = (list.data || []).filter((o) => o && o.name);
      } catch (e) { storageObjects = []; }

      const docCard = (label, path, meta) => {
        return '<div class="doc" data-path="' + esc(path || "") + '">' +
          '<div class="doc-head"><span>' + esc(label) + "</span>" + (path ? '<span class="badge badge-info">Présent</span>' : '<span class="badge badge-warn">Absent</span>') + "</div>" +
          '<div class="doc-body" data-slot="' + esc(path || "") + '">' + (path ? "Chargement de l'aperçu sécurisé…" : "Aucun fichier déclaré pour cette pièce.") + "</div>" +
          '<div class="doc-foot">' + (path ? '<button class="btn btn-ghost btn-sm" type="button" data-sign="' + esc(path) + '">Ouvrir (URL signée)</button>' : "") +
          (meta ? '<span class="small muted">' + esc(meta) + "</span>" : "") + "</div></div>";
      };

      let body = "";
      body += '<div class="card"><div class="card-body">';
      body += '<div class="flex" style="gap:12px;align-items:flex-start"><div style="width:48px;height:48px;border-radius:14px;background:var(--night);color:#fff;display:grid;place-items:center;font-weight:800">' +
        esc((t.name || "?").slice(0, 2).toUpperCase()) + "</div><div class=\"grow\"><div class=\"flex\" style=\"gap:8px;flex-wrap:wrap\"><b style=\"font-size:15px\">" + esc(t.name || "—") +
        "</b>" + badgeFor("verification", t.verification_status) + (t.verified ? '<span class="badge badge-ok">Vérifié</span>' : "") + "</div>" +
        '<div class="small muted">' + esc(profile.email || "—") + " · " + esc(profile.phone || "—") + " · " + esc(t.city || "—") + "</div></div></div>";
      body += '<hr class="sep" /><dl class="kv">' +
        "<dt>Type de pièce</dt><dd>" + esc(pv.kyc_document_type || "—") + "</dd>" +
        "<dt>Soumis le</dt><dd>" + esc(pv.kyc_submitted_at ? dt(pv.kyc_submitted_at) : "Jamais") + "</dd>" +
        "<dt>Dernière modification</dt><dd>" + esc(pv.kyc_last_modified_at ? dt(pv.kyc_last_modified_at) : "—") + "</dd>" +
        "<dt>Services déclarés</dt><dd>" + ((t.services || []).map((s) => '<span class="chip">' + esc(s) + "</span>").join(" ") || "—") + "</dd>" +
        "<dt>Tarif indicatif</dt><dd>" + money(t.indicative_price) + "</dd>" +
        "<dt>Note</dt><dd>" + (t.rating ? esc(t.rating) + " / 5 (" + nfmt(t.review_count) + " avis)" : "Aucun avis") + "</dd>" +
        "<dt>Commission due</dt><dd>" + money(pv.commission_due) + "</dd>" +
        "<dt>Coordonnées de versement</dt><dd>" + esc((pv.payout_network || "—") + " " + (pv.payout_phone || "")) + "</dd>" +
        "</dl>";
      if (t.bio) body += '<div class="notice small" style="margin-top:12px">' + esc(t.bio) + "</div>";
      body += "</div></div>";

      body += '<div class="card"><div class="card-head"><h3>Pièces d\'identité</h3><div class="grow"></div><span class="small muted">bucket privé « kyc »</span></div><div class="card-body">';
      body += '<div class="docs">';
      body += docCard("Recto", frontPath, pv.kyc_front_mime ? pv.kyc_front_mime + " · " + Math.round((pv.kyc_front_size || 0) / 1024) + " Ko" : "");
      body += docCard("Verso", backPath, pv.kyc_back_mime ? pv.kyc_back_mime + " · " + Math.round((pv.kyc_back_size || 0) / 1024) + " Ko" : "");
      if (legacyPath && legacyPath !== frontPath && legacyPath !== backPath) body += docCard("Document historique", legacyPath, "");
      if (!frontPath && !backPath && !legacyPath) {
        body += '<div class="notice warn" style="grid-column:1/-1">Aucun document n\'est déclaré en base pour ce dossier : l\'approbation est impossible (recto + verso obligatoires).</div>';
      }
      body += "</div>";
      if (storageObjects.length) {
        body += '<hr class="sep" /><div class="small muted" style="margin-bottom:6px">Fichiers réellement présents dans le dossier privé de ce technicien :</div><div class="flex flex-wrap">';
        storageObjects.forEach((o) => {
          const full = t.id + "/" + o.name;
          body += '<button class="btn btn-ghost btn-sm" type="button" data-sign="' + esc(full) + '">' + esc(o.name) + "</button>";
        });
        body += "</div>";
      }
      body += "</div></div>";

      body += '<div class="card"><div class="card-head"><h3>Décision</h3></div><div class="card-body">';
      if (isSelf) {
        body += '<div class="notice bad">Vous ne pouvez pas examiner votre propre dossier. La base refuse cette opération.</div>';
      } else {
        body += '<label class="field"><span>Motif / commentaire (obligatoire pour un refus — 5 caractères minimum)</span>' +
          '<textarea class="textarea" id="kycNote" placeholder="Ex. : recto illisible, pièce expirée, nom différent du profil…"></textarea></label>';
        body += '<div class="flex flex-wrap">' +
          (t.verification_status === "pending" ? '<button class="btn btn-ghost" type="button" id="kycStart">Marquer « en examen »</button>' : "") +
          '<button class="btn btn-ok" type="button" id="kycApprove">Approuver la vérification</button>' +
          '<button class="btn btn-danger" type="button" id="kycReject">Refuser</button>' +
          '<button class="btn btn-ghost" type="button" id="kycResubmit">Demander une re-soumission</button>' +
          "</div>";
        body += '<div class="small muted" style="margin-top:10px">Ces actions passent par la fonction <span class="mono">review_kyc_dossier</span> : contrôle administrateur, refus de l\'auto-validation, journalisation et notification au technicien.</div>';
      }
      body += "</div></div>";

      body += '<div class="card"><div class="card-head"><h3>Historique des décisions</h3></div><div class="card-body">' +
        (history.length
          ? '<ul class="timeline">' + history.map((k) => '<li class="' + (k.action === "approved" ? "hot" : "") + '"><div class="when">' + esc(dt(k.created_at)) + "</div>" +
            '<div class="what">' + esc(k.action) + "</div>" + (k.note ? '<div class="small">' + esc(k.note) + "</div>" : "") +
            '<div class="small muted">administrateur ' + esc(uidShort(k.admin_id)) + (k.document_type ? " · pièce " + esc(k.document_type) : "") + "</div></li>").join("") + "</ul>"
          : emptyState("Aucune décision", "Ce dossier n'a pas encore été examiné.")) +
        "</div></div>";

      const drawer = $(".drawer", root);
      $(".drawer-head .sub", root).textContent = (profile.email || t.id) + " · " + t.id;
      $(".drawer-body", root).innerHTML = body;

      // Aperçus : URL signées, chargées une par une et jamais mises en cache longue.
      const paths = Array.from(new Set([frontPath, backPath, legacyPath].filter(Boolean)));
      for (const pth of paths) {
        const slot = $('[data-slot="' + cssEscape(pth) + '"]', drawer);
        if (!slot) continue;
        try {
          const url = await signedUrlFor("kyc", pth);
          slot.outerHTML = '<img alt="Document KYC" src="' + esc(url) + '" data-full="' + esc(url) + '" />';
        } catch (e) {
          slot.innerHTML = '<span class="badge badge-bad">Aperçu impossible</span><div class="small" style="margin-top:6px">' + esc(e.message) + "</div>";
        }
      }
      $$("img[data-full]", drawer).forEach((img) => { img.onclick = () => lightbox(img.getAttribute("data-full")); });
      $$("[data-sign]", drawer).forEach((btn) => {
        btn.onclick = async () => {
          const pth = btn.getAttribute("data-sign");
          btn.disabled = true;
          try {
            const url = await signedUrlFor("kyc", pth);
            lightbox(url);
          } catch (e) { toast(e.message, "bad", "Document"); }
          btn.disabled = false;
        };
      });

      const act = async (decision, label) => {
        const note = ($("#kycNote", drawer) || {}).value || "";
        if (decision === "approved") {
          const ok = await modal({
            title: "Approuver la vérification ?",
            message: "Le technicien devient vérifié et pourra activer sa disponibilité. La décision est datée, signée par votre compte et notifiée au technicien.",
            confirmLabel: "Approuver"
          });
          if (!ok) return;
        }
        if (decision !== "approved" && note.trim().length < 5) {
          toast("Un motif d'au moins 5 caractères est exigé pour un refus.", "bad", "Motif requis");
          return;
        }
        try {
          const res = await rest.rpc("review_kyc_dossier", { p_uid: t.id, p_decision: decision, p_note: decision === "approved" ? null : note.trim() });
          toast(label + " — statut : " + ((res.data && res.data.status) || decision), "ok", "Décision enregistrée");
          closeOverlay();
          await refreshStats(true);
          loadKyc();
        } catch (e) { toast(e.message, "bad", "Décision refusée"); }
      };

      const bStart = $("#kycStart", drawer);
      if (bStart) bStart.onclick = async () => {
        bStart.disabled = true;
        try {
          await rest.rpc("start_kyc_review", { p_uid: t.id });
          toast("Dossier marqué en cours d'examen.", "ok");
          closeOverlay(); loadKyc();
        } catch (e) { toast(e.message, "bad"); bStart.disabled = false; }
      };
      const bApprove = $("#kycApprove", drawer);
      if (bApprove) bApprove.onclick = () => act("approved", "Dossier approuvé");
      const bReject = $("#kycReject", drawer);
      if (bReject) bReject.onclick = () => act("rejected", "Dossier refusé");
      const bResub = $("#kycResubmit", drawer);
      if (bResub) bResub.onclick = () => act("resubmission_required", "Re-soumission demandée");
    } catch (e) {
      $(".drawer-body", root).innerHTML = emptyState("Erreur", e.message);
    }
  }

  function cssEscape(value) {
    return String(value).replace(/["\\]/g, "\\$&");
  }


  /* =====================================================================
     VUE — MISSIONS
     Lecture + historique. Aucune édition de montant : les prix, statuts et
     commissions ne passent que par les RPC (respond_to_mission,
     update_mission_status) déjà utilisées par l'application mobile.
     ===================================================================== */
  const missionsUi = { q: "", status: "", payment: "", service: "", page: 0, per: 25 };

  VIEWS.missions = async function (view) {
    view.innerHTML =
      '<div class="card"><div class="card-head"><div class="filters">' +
        '<input class="input input-sm search" id="mSearch" placeholder="Rechercher : client, technicien, ville, description…" />' +
        '<select class="select select-sm" id="mStatus"><option value="">Tous les statuts</option>' +
          ["pending", "accepted", "en_route", "in_progress", "completed", "cancelled", "refused"].map((s) => '<option value="' + s + '">' + s.replace("_", " ") + "</option>").join("") +
        "</select>" +
        '<select class="select select-sm" id="mPay"><option value="">Tous les paiements</option>' +
          ["unpaid", "pending", "paid", "cash", "failed"].map((s) => '<option value="' + s + '">' + s + "</option>").join("") +
        "</select>" +
        '<select class="select select-sm" id="mService"><option value="">Tous les services</option>' +
          ["electricite", "plomberie", "mecanique", "climatisation", "informatique", "autres"].map((s) => '<option value="' + s + '">' + s + "</option>").join("") +
        "</select>" +
      '</div><div class="grow"></div><span class="small muted" id="mCount"></span></div><div id="mTable"></div></div>';

    $("#mStatus").value = missionsUi.status;
    $("#mPay").value = missionsUi.payment;
    $("#mService").value = missionsUi.service;
    $("#mSearch").oninput = debounce(() => { missionsUi.q = $("#mSearch").value.trim(); missionsUi.page = 0; loadMissions(); }, 320);
    $("#mStatus").onchange = () => { missionsUi.status = $("#mStatus").value; missionsUi.page = 0; loadMissions(); };
    $("#mPay").onchange = () => { missionsUi.payment = $("#mPay").value; missionsUi.page = 0; loadMissions(); };
    $("#mService").onchange = () => { missionsUi.service = $("#mService").value; missionsUi.page = 0; loadMissions(); };
    await loadMissions();
  };

  async function loadMissions() {
    const box = $("#mTable");
    if (!box) return;
    box.innerHTML = emptyState("Chargement…");
    const f = ["select=id,client_id,client_name,technician_id,technician_name,service_type,description,address,city,status,payment_status,payment_method,indicative_price,agreed_price,commission_amount,commission_paid,rating,created_at,updated_at"];
    if (missionsUi.q) f.push("or=(client_name.ilike.*" + sanitizeTerm(missionsUi.q) + "*,technician_name.ilike.*" + sanitizeTerm(missionsUi.q) + "*,city.ilike.*" + sanitizeTerm(missionsUi.q) + "*,description.ilike.*" + sanitizeTerm(missionsUi.q) + "*)");
    if (missionsUi.status) f.push("status=" + eq(missionsUi.status));
    if (missionsUi.payment) f.push("payment_status=" + eq(missionsUi.payment));
    if (missionsUi.service) f.push("service_type=" + eq(missionsUi.service));
    f.push("order=created_at.desc", "limit=" + missionsUi.per, "offset=" + missionsUi.page * missionsUi.per);

    try {
      const res = await rest.select("missions", f.join("&"));
      const rows = res.data || [];
      const total = res.total === null ? rows.length : res.total;
      $("#mCount").textContent = nfmt(total) + " mission(s)";

      const rowsHtml = rows.map((m) => '<tr class="clickable" data-mission="' + esc(m.id) + '">' +
        '<td class="small nowrap">' + esc(dshort(m.created_at)) + "</td>" +
        "<td><b>" + esc(m.client_name || "—") + '</b><div class="small muted">' + esc(m.city || "") + "</div></td>" +
        "<td>" + esc(m.technician_name || "Non assigné") + "</td>" +
        '<td><span class="chip">' + esc(m.service_type || "—") + "</span></td>" +
        "<td>" + badgeFor("mission", m.status) + "</td>" +
        "<td>" + badgeFor("payStatus", m.payment_status) + "</td>" +
        '<td class="right nowrap">' + money(m.agreed_price || m.indicative_price) + "</td>" +
        '<td class="right nowrap small">' + money(m.commission_amount) + "</td>" +
        "</tr>").join("");

      box.innerHTML = rowsHtml
        ? tableWrap(["Date", "Client", "Technicien", "Service", "Statut", "Paiement", { label: "Montant", align: "right" }, { label: "Commission", align: "right" }], rowsHtml)
        : emptyState("Aucune mission", "Les missions créées depuis l'application mobile apparaîtront ici.");

      box.appendChild(pager(total, missionsUi.page, missionsUi.per, (p) => { missionsUi.page = p; loadMissions(); }));
      $$("[data-mission]", box).forEach((tr) => { tr.onclick = () => openMissionDrawer(tr.getAttribute("data-mission")); });
    } catch (e) {
      box.innerHTML = emptyState("Erreur de chargement", e.message);
    }
  }

  async function openMissionDrawer(missionId) {
    const root = $("#overlayRoot");
    root.innerHTML = '<div class="drawer-backdrop"></div><aside class="drawer"><div class="drawer-head"><div><h2>Mission</h2><div class="sub">Chargement…</div></div><button class="close-x" type="button">×</button></div><div class="drawer-body">' + emptyState("Chargement…") + "</div></aside>";
    $(".drawer-backdrop", root).onclick = closeOverlay;
    $(".close-x", root).onclick = closeOverlay;

    try {
      const res = await rest.select("missions", qs({
        id: eq(missionId),
        select: "id,client_id,client_name,client_phone,technician_id,technician_name,technician_phone,service_type,description,address,city,photo_url,indicative_price,agreed_price,status,payment_status,payment_method,commission_amount,commission_paid,rating,review,cancel_reason,payout_status,created_at,updated_at"
      }));
      const m = (res.data || [])[0];
      if (!m) throw new Error("Mission introuvable ou non accessible avec vos droits.");

      const results = await Promise.all([
        rest.select("mission_events", qs({ mission_id: eq(m.id), select: "id,event,from_value,to_value,actor_id,note,created_at", order: "created_at.asc", limit: 200 })).catch(() => ({ data: [] })),
        rest.select("payments", qs({ mission_id: eq(m.id), select: "id,type,amount,status,method,reference,created_at,verified_at", order: "created_at.desc" })).catch(() => ({ data: [] }))
      ]);
      const events = results[0].data || [];
      const pays = results[1].data || [];

      let body = "";
      body += '<div class="card"><div class="card-body">';
      body += '<div class="flex flex-wrap" style="gap:8px"><b style="font-size:15px">' + esc(m.client_name || "Client") + " → " + esc(m.technician_name || "technicien non assigné") + "</b>" +
        badgeFor("mission", m.status) + badgeFor("payStatus", m.payment_status) + "</div>";
      body += '<div class="small muted" style="margin-top:4px">' + esc(m.city || "") + " · " + esc(m.address || "") + "</div>";
      body += '<hr class="sep" /><dl class="kv">' +
        '<dt>Identifiant</dt><dd class="mono">' + esc(m.id) + "</dd>" +
        "<dt>Service</dt><dd>" + esc(m.service_type || "—") + "</dd>" +
        "<dt>Description</dt><dd>" + esc(m.description || "—") + "</dd>" +
        "<dt>Prix indicatif</dt><dd>" + money(m.indicative_price) + "</dd>" +
        "<dt>Prix convenu</dt><dd>" + money(m.agreed_price) + "</dd>" +
        "<dt>Commission</dt><dd>" + money(m.commission_amount) + (m.commission_paid ? ' <span class="badge badge-ok">réglée</span>' : ' <span class="badge badge-warn">due</span>') + "</dd>" +
        "<dt>Mode de paiement</dt><dd>" + esc(m.payment_method || "—") + "</dd>" +
        "<dt>Versement technicien</dt><dd>" + esc(m.payout_status || "—") + "</dd>" +
        "<dt>Créée le</dt><dd>" + esc(dt(m.created_at)) + "</dd>" +
        "<dt>Dernière modification</dt><dd>" + esc(dt(m.updated_at)) + "</dd>" +
        (m.cancel_reason ? "<dt>Motif d'annulation</dt><dd>" + esc(m.cancel_reason) + "</dd>" : "") +
        (m.rating ? "<dt>Évaluation client</dt><dd>" + esc(m.rating) + " / 5" + (m.review ? " — " + esc(m.review) : "") + "</dd>" : "") +
        "</dl>";
      body += '<div class="notice small" style="margin-top:12px">Les montants, statuts et commissions sont en lecture seule ici : ils ne peuvent être modifiés que par les fonctions serveur du parcours métier. Aucune écriture financière n\'est possible depuis cette console.</div>';
      body += "</div></div>";

      body += '<div class="card"><div class="card-head"><h3>Historique des changements</h3><div class="grow"></div><span class="small muted">' + events.length + " évènement(s)</span></div><div class=\"card-body\">" +
        (events.length
          ? '<ul class="timeline">' + events.map((e) => '<li class="' + (e.event === "status" ? "hot" : "") + '">' +
              '<div class="when">' + esc(dt(e.created_at)) + " · " + esc(uidShort(e.actor_id)) + "</div>" +
              '<div class="what">' + esc(eventLabel(e.event)) + (e.from_value || e.to_value ? " : " + esc(e.from_value || "—") + " → " + esc(e.to_value || "—") : "") + "</div>" +
              (e.note ? '<div class="small">' + esc(e.note) + "</div>" : "") + "</li>").join("") + "</ul>"
          : '<div class="notice warn">Aucun évènement enregistré. L\'historique est alimenté à partir de maintenant par un déclencheur serveur ; les missions antérieures n\'ont pas d\'historique reconstituable (aucune donnée n\'a été inventée).</div>') +
        "</div></div>";

      if (pays.length) {
        body += '<div class="card pad0"><div class="card-head"><h3>Paiements liés</h3></div>' +
          tableWrap(["Date", "Type", "Statut", { label: "Montant", align: "right" }, "Référence"],
            pays.map((p) => '<tr class="clickable" data-pay="' + esc(p.id) + '"><td class="small nowrap">' + esc(dshort(p.created_at)) + "</td><td>" + badgeFor("payType", p.type) +
              "</td><td>" + badgeFor("payment", String(p.status || "").toUpperCase()) + '</td><td class="right nowrap">' + money(p.amount) +
              '</td><td class="small mono">' + esc(p.reference || p.id.slice(0, 8)) + "</td></tr>").join("")) + "</div>";
      }

      $(".drawer-head .sub", root).textContent = m.client_name + " · " + dshort(m.created_at);
      $(".drawer-body", root).innerHTML = body;
      $$("[data-pay]", root).forEach((tr) => {
        tr.onclick = () => { closeOverlay(); openPaymentDrawer(tr.getAttribute("data-pay")); };
      });
    } catch (e) {
      $(".drawer-body", root).innerHTML = emptyState("Erreur", e.message);
    }
  }

  function eventLabel(event) {
    const map = {
      created: "Mission créée", status: "Changement de statut", payment_status: "Changement de statut de paiement",
      assignment: "Assignation", agreed_price: "Prix convenu", commission: "Commission recalculée", commission_paid: "Commission réglée"
    };
    return map[event] || event;
  }

  /* =====================================================================
     VUE — PAIEMENTS
     Le statut affiché est TOUJOURS celui de la base. Le bouton de
     vérification appelle la fonction serveur existante
     `verify-saspay-payment`, seule autorité pour passer un paiement à
     SUCCESS (avec le webhook). Aucun basculement local n'est possible.
     ===================================================================== */
  const payUi = { q: "", type: "", status: "", page: 0, per: 25 };

  VIEWS.payments = async function (view) {
    view.innerHTML =
      '<div class="card"><div class="card-head"><div class="filters">' +
        '<select class="select select-sm" id="pStatus"><option value="">Tous les statuts</option>' +
          ["PENDING", "SUCCESS", "FAILED", "CANCELLED"].map((s) => '<option value="' + s + '">' + s + "</option>").join("") + "</select>" +
        '<select class="select select-sm" id="pType"><option value="">Tous les types</option>' +
          [["mission_full", "Mission"], ["commission", "Commission"], ["subscription", "Abonnement"], ["boost", "Mise en avant"]].map((t) => '<option value="' + t[0] + '">' + t[1] + "</option>").join("") + "</select>" +
        '<input class="input input-sm search" id="pSearch" placeholder="Référence SasPay, identifiant de transaction…" />' +
      '</div><div class="grow"></div><span class="small muted" id="pCount"></span></div><div id="pTable"></div></div>' +
      '<div class="notice" style="margin-top:14px"><b>Aucun statut n\'est décidé ici.</b> Un paiement ne peut devenir « Confirmé » que par le webhook SasPay signé ' +
      'ou par la fonction serveur <span class="mono">verify-saspay-payment</span> qui interroge SasPay puis appelle ' +
      '<span class="mono">apply_payment_success</span> (réservée au service_role). Le bouton « Vérifier » ne fait que demander cette vérification.</div>';

    $("#pStatus").value = payUi.status;
    $("#pType").value = payUi.type;
    $("#pStatus").onchange = () => { payUi.status = $("#pStatus").value; payUi.page = 0; loadPayments(); };
    $("#pType").onchange = () => { payUi.type = $("#pType").value; payUi.page = 0; loadPayments(); };
    $("#pSearch").oninput = debounce(() => { payUi.q = $("#pSearch").value.trim(); payUi.page = 0; loadPayments(); }, 320);
    await loadPayments();
  };

  async function loadPayments() {
    const box = $("#pTable");
    if (!box) return;
    box.innerHTML = emptyState("Chargement…");
    const f = ["select=id,uid,type,mission_id,amount,currency,commission_amount,technician_net,status,method,reference,saspay_payment_id,error,created_at,verified_at"];
    if (payUi.status) f.push("status=" + eq(payUi.status));
    if (payUi.type) f.push("type=" + eq(payUi.type));
    if (payUi.q) {
      const term = sanitizeTerm(payUi.q);
      const asId = /^[0-9a-f-]{36}$/i.test(payUi.q) ? payUi.q : "00000000-0000-0000-0000-000000000000";
      f.push("or=(reference.ilike.*" + term + "*,saspay_payment_id.ilike.*" + term + "*,id.eq." + asId + ")");
    }
    f.push("order=created_at.desc", "limit=" + payUi.per, "offset=" + payUi.page * payUi.per);

    try {
      const res = await rest.select("payments", f.join("&"));
      const rows = res.data || [];
      const total = res.total === null ? rows.length : res.total;
      const users = await profilesMap(rows.map((r) => r.uid));
      $("#pCount").textContent = nfmt(total) + " transaction(s)";

      const rowsHtml = rows.map((p) => '<tr class="clickable" data-payment="' + esc(p.id) + '">' +
        '<td class="small nowrap">' + esc(dshort(p.created_at)) + "</td>" +
        "<td><b>" + esc((users[p.uid] && users[p.uid].name) || uidShort(p.uid)) + '</b><div class="small muted">' + esc((users[p.uid] && users[p.uid].role) || "") + "</div></td>" +
        "<td>" + badgeFor("payType", p.type) + "</td>" +
        '<td class="right nowrap"><b>' + money(p.amount) + "</b></td>" +
        "<td>" + badgeFor("payment", String(p.status || "").toUpperCase()) + "</td>" +
        '<td class="small">' + esc(p.method || "—") + "</td>" +
        '<td class="small mono">' + esc(p.reference || (p.saspay_payment_id ? String(p.saspay_payment_id).slice(0, 14) : "—")) + "</td>" +
        '<td class="small nowrap">' + esc(p.verified_at ? dshort(p.verified_at) : "—") + "</td>" +
        "</tr>").join("");

      box.innerHTML = rowsHtml
        ? tableWrap(["Date", "Utilisateur", "Type", { label: "Montant", align: "right" }, "Statut", "Méthode", "Référence", "Vérifié le"], rowsHtml)
        : emptyState("Aucune transaction", "Aucun paiement enregistré pour ces filtres.");

      box.appendChild(pager(total, payUi.page, payUi.per, (p) => { payUi.page = p; loadPayments(); }));
      $$("[data-payment]", box).forEach((tr) => { tr.onclick = () => openPaymentDrawer(tr.getAttribute("data-payment")); });
    } catch (e) {
      box.innerHTML = emptyState("Erreur de chargement", e.message);
    }
  }

  async function openPaymentDrawer(paymentId) {
    const root = $("#overlayRoot");
    root.innerHTML = '<div class="drawer-backdrop"></div><aside class="drawer"><div class="drawer-head"><div><h2>Transaction</h2><div class="sub">Chargement…</div></div><button class="close-x" type="button">×</button></div><div class="drawer-body">' + emptyState("Chargement…") + "</div></aside>";
    $(".drawer-backdrop", root).onclick = closeOverlay;
    $(".close-x", root).onclick = closeOverlay;

    try {
      const detail = await rest.rpc("admin_payment_detail", { p_payment: paymentId });
      const d = detail.data || {};
      const p = d.payment || {};
      const user = d.user || {};
      const mission = d.mission || null;
      const ledger = d.ledger || [];
      const events = d.missionEvents || [];
      const verifications = d.verifications || [];
      const ent = d.entitlement;

      let body = "";
      body += '<div class="card"><div class="card-body">';
      body += '<div class="flex flex-wrap" style="gap:8px"><b style="font-size:16px">' + money(p.amount) + "</b>" + badgeFor("payType", p.type) + badgeFor("payment", String(p.status || "").toUpperCase()) + "</div>";
      body += '<hr class="sep" /><dl class="kv">' +
        '<dt>Identifiant</dt><dd class="mono">' + esc(p.id) + "</dd>" +
        "<dt>Utilisateur</dt><dd>" + esc(user.name || "—") + ' <span class="small muted">(' + esc(user.role || "—") + (user.blocked ? " · suspendu" : "") + ")</span></dd>" +
        "<dt>Mission</dt><dd>" + (mission ? '<a href="#" id="gotoMission">' + esc(uidShort(mission.id)) + "</a> · " + badgeFor("mission", mission.status) : "—") + "</dd>" +
        "<dt>Montant</dt><dd>" + money(p.amount) + " " + esc(p.currency || "XOF") + "</dd>" +
        "<dt>Commission prévue</dt><dd>" + money(p.commission_amount) + "</dd>" +
        "<dt>Net technicien</dt><dd>" + money(p.technician_net) + "</dd>" +
        "<dt>Taux premium appliqué</dt><dd>" + (p.premium_rate ? pct(p.premium_rate) : "—") + "</dd>" +
        "<dt>Statut (base)</dt><dd>" + esc(p.status || "—") + "</dd>" +
        "<dt>Méthode</dt><dd>" + esc(p.method || "—") + "</dd>" +
        '<dt>Référence</dt><dd class="mono">' + esc(p.reference || "—") + "</dd>" +
        '<dt>ID SasPay</dt><dd class="mono">' + esc(p.saspay_payment_id || "—") + "</dd>" +
        '<dt>Session SasPay</dt><dd class="mono">' + esc(p.saspay_session_id || "—") + "</dd>" +
        "<dt>Source</dt><dd>" + esc(p.source || "—") + "</dd>" +
        "<dt>Créée le</dt><dd>" + esc(dt(p.created_at)) + "</dd>" +
        "<dt>Vérifiée le</dt><dd>" + esc(p.verified_at ? dt(p.verified_at) : "Jamais") + "</dd>" +
        (p.error ? '<dt>Dernière erreur</dt><dd class="small">' + esc(p.error) + "</dd>" : "") +
        "</dl>";
      body += '<div class="flex" style="margin-top:14px;flex-wrap:wrap">' +
        (p.checkout_url ? '<a class="btn btn-ghost btn-sm" href="' + esc(p.checkout_url) + '" target="_blank" rel="noopener noreferrer">Ouvrir le checkout SasPay</a>' : "") +
        (String(p.status || "").toUpperCase() === "PENDING" ? '<button class="btn btn-sm" type="button" id="verifyBtn">Vérifier auprès de SasPay</button>' : "") +
        "</div>";
      body += '<div class="small muted" style="margin-top:10px">La vérification interroge SasPay avec la clé serveur, puis applique le résultat uniquement si le serveur confirme. Aucune valeur n\'est forcée depuis ce navigateur.</div>';
      body += "</div></div>";

      body += '<div class="card"><div class="card-head"><h3>Journal financier rattaché</h3></div><div class="card-body">' +
        (ledger.length
          ? '<ul class="timeline">' + ledger.map((l) => '<li class="hot"><div class="when">' + esc(dt(l.created_at)) + "</div>" +
              '<div class="what">' + esc(l.event_type) + " · brut " + money(l.gross_amount) + " · commission " + money(l.commission_delta) + " · net " + money(l.net_amount) + "</div>" +
              (l.note ? '<div class="small muted">' + esc(l.note) + "</div>" : "") +
              '<div class="small muted">solde après : ' + money(l.balance_after) + "</div></li>").join("") + "</ul>"
          : '<div class="small muted">Aucune écriture comptable liée : la transaction n\'a pas été appliquée (ou est en attente).</div>') +
        "</div></div>";

      if (ent) {
        body += '<div class="card"><div class="card-head"><h3>Droit acheté</h3></div><div class="card-body"><dl class="kv">' +
          "<dt>Type</dt><dd>" + esc(ent.kind) + '</dd><dt>Source</dt><dd>' + esc(ent.source) + "</dd>" +
          "<dt>Du</dt><dd>" + esc(dt(ent.starts_at)) + '</dd><dt>Au</dt><dd>' + esc(dt(ent.expires_at)) + "</dd>" +
          "<dt>Statut</dt><dd>" + esc(ent.status) + "</dd></dl></div></div>";
      }

      body += '<div class="card"><div class="card-head"><h3>Historique des vérifications</h3></div><div class="card-body">' +
        ((events.length || verifications.length)
          ? '<ul class="timeline">' +
            events.map((e) => '<li><div class="when">' + esc(dt(e.at)) + '</div><div class="what">Mission : ' + esc(eventLabel(e.event)) + (e.to ? " → " + esc(e.to) : "") + "</div></li>").join("") +
            verifications.map((v) => '<li class="hot"><div class="when">' + esc(dt(v.at)) + '</div><div class="what">' + esc(v.action) + "</div>" +
              '<div class="small muted">' + esc(v.actor || "—") + (v.note ? " · " + esc(v.note) : "") + "</div></li>").join("") +
            "</ul>"
          : '<div class="small muted">Aucune vérification enregistrée pour cette transaction. Le journal conserve chaque demande de vérification effectuée depuis ce tableau de bord.</div>') +
        "</div></div>";

      $(".drawer-head .sub", root).textContent = (user.name || uidShort(p.uid)) + " · " + money(p.amount);
      $(".drawer-body", root).innerHTML = body;

      const gm = $("#gotoMission", root);
      if (gm) gm.onclick = (ev) => { ev.preventDefault(); closeOverlay(); openMissionDrawer(mission.id); };

      const vb = $("#verifyBtn", root);
      if (vb) vb.onclick = async () => {
        vb.disabled = true;
        vb.textContent = "Vérification…";
        try {
          try { await rest.rpc("log_payment_check", { p_payment: p.id }); } catch (e) { /* journalisation non bloquante */ }
          const res = await api("/functions/v1/verify-saspay-payment", { method: "POST", body: { paymentId: p.id } });
          const data = res.data || {};
          if (data.paid) toast("Paiement confirmé par SasPay et appliqué par le serveur.", "ok", "Confirmé");
          else toast("SasPay renvoie : " + (data.status || "statut inconnu") + ". Rien n'a été modifié.", "", "Statut distant");
          closeOverlay();
          if (state.route.indexOf("payments") >= 0) loadPayments();
          if (state.route.indexOf("overview") >= 0) route();
        } catch (e) {
          toast(e.message, "bad", "Vérification impossible");
          vb.disabled = false;
          vb.textContent = "Vérifier auprès de SasPay";
        }
      };
    } catch (e) {
      $(".drawer-body", root).innerHTML = emptyState("Erreur", e.message);
    }
  }


  /* =====================================================================
     VUE — COMMISSIONS
     Les taux sont lus dans `settings`. Aucune écriture rétroactive : les
     commissions déjà calculées (missions.commission_amount, financial_ledger)
     ne sont jamais recalculées par cette console.
     ===================================================================== */
  VIEWS.commissions = async function (view) {
    const results = await Promise.all([
      rest.select("settings", qs({ id: eq("monetization"), select: "commission_rate,premium_commission_rate,premium_price,boost_price,premium_days,boost_days,debt_limit,updated_at" })),
      rest.select("technician_private", qs({ select: "id,total_earnings,commission_due,commission_rate,payout_phone,payout_network,updated_at", order: "commission_due.desc", limit: 200 })),
      rest.select("missions", qs({ select: "id,commission_amount,commission_paid,status,created_at", status: eq("completed"), limit: 1000, order: "created_at.desc" })),
      rest.select("financial_ledger", qs({ select: "id,event_type,technician_id,mission_id,gross_amount,commission_delta,net_amount,balance_after,note,created_at", event_type: "in.(commission_accrued,commission_settled,correction_credit,correction_debit)", order: "created_at.desc", limit: 100 })),
      rest.select("mission_disputes", qs({ select: "id,mission_id,opened_by,status,reason,claimed_amount,resolved_by,resolution_note,adjustment_delta,created_at,resolved_at", order: "created_at.desc", limit: 100 }))
    ]);
    const settings = (results[0].data || [])[0] || {};
    const techs = results[1].data || [];
    const completed = results[2].data || [];
    const ledger = results[3].data || [];
    const disputes = results[4].data || [];
    const names = await profilesMap(techs.map((t) => t.id));

    const generated = completed.reduce((s, m) => s + Number(m.commission_amount || 0), 0);
    const settled = completed.filter((m) => m.commission_paid).reduce((s, m) => s + Number(m.commission_amount || 0), 0);
    const dueTotal = techs.reduce((s, t) => s + Number(t.commission_due || 0), 0);
    const overLimit = techs.filter((t) => Number(t.commission_due || 0) > Number(settings.debt_limit || 0));

    let html = "";
    html += '<div class="cards">' +
      statCard("Taux standard", pct(settings.commission_rate), "Configuré côté serveur", "accent", "sm") +
      statCard("Taux Premium", pct(settings.premium_commission_rate), "Appliqué aux techniciens Premium", "", "sm") +
      statCard("Commissions générées", money(generated), completed.length + " mission(s) terminée(s)", "ok", "sm") +
      statCard("Déjà réglées", money(settled), money(generated - settled) + " en attente de règlement", "", "sm") +
      statCard("Soldes dus (techniciens)", money(dueTotal), overLimit.length + " au-delà du plafond", dueTotal > 0 ? "warn" : "", "sm") +
      "</div>";

    html += '<div class="card" style="margin-top:14px"><div class="card-body"><div class="notice"><b>Règle de non-rétroactivité :</b> ' +
      'le taux est figé au moment du calcul dans <span class="mono">payments.premium_rate</span> et <span class="mono">financial_ledger.commission_rate</span>. ' +
      "Modifier le réglage n'altère aucune commission passée ; le changement est journalisé avec la date et l'auteur. Plafond de dette technicien : " +
      money(settings.debt_limit) + " (bloque l'activation de la disponibilité au-delà).</div></div></div>";

    html += '<div class="section-title"><h2>Soldes par technicien</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (techs.length
        ? tableWrap(["Technicien", { label: "Commission due", align: "right" }, "Taux", { label: "Gains cumulés", align: "right" }, "Versement", "État"],
            techs.map((t) => {
              const over = Number(t.commission_due || 0) > Number(settings.debt_limit || 0);
              return '<tr><td><b>' + esc((names[t.id] && names[t.id].name) || uidShort(t.id)) + "</b></td>" +
                '<td class="right nowrap"><b>' + money(t.commission_due) + "</b></td>" +
                '<td class="small">' + pct(t.commission_rate) + "</td>" +
                '<td class="right nowrap small">' + money(t.total_earnings) + "</td>" +
                '<td class="small">' + esc((t.payout_network || "—") + " " + (t.payout_phone || "")) + "</td>" +
                "<td>" + (over ? '<span class="badge badge-bad">Plafond dépassé</span>' : Number(t.commission_due || 0) > 0 ? '<span class="badge badge-warn">À régler</span>' : '<span class="badge badge-ok">À jour</span>') + "</td></tr>";
            }).join(""))
        : emptyState("Aucun technicien")) + "</div>";

    html += '<div class="section-title"><h2>Historique des reversements et corrections</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (ledger.length
        ? tableWrap(["Date", "Événement", "Technicien", { label: "Commission", align: "right" }, { label: "Solde après", align: "right" }, "Note"],
            ledger.map((l) => '<tr><td class="small nowrap">' + esc(dt(l.created_at)) + "</td><td>" + esc(l.event_type) +
              '</td><td class="small">' + esc((names[l.technician_id] && names[l.technician_id].name) || uidShort(l.technician_id)) +
              '</td><td class="right nowrap">' + money(l.commission_delta) + '</td><td class="right nowrap small">' + money(l.balance_after) +
              '</td><td class="small">' + esc(l.note || "—") + "</td></tr>").join(""))
        : emptyState("Aucune écriture", "Les commissions calculées et les règlements apparaîtront ici.")) + "</div>";

    html += '<div class="section-title"><h2>Litiges de commission</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (disputes.length
        ? tableWrap(["Ouvert le", "Mission", "Statut", { label: "Montant réclamé", align: "right" }, "Motif", "Résolution"],
            disputes.map((d) => '<tr><td class="small nowrap">' + esc(dshort(d.created_at)) + '</td><td class="small mono">' + esc(uidShort(d.mission_id)) +
              "</td><td>" + badgeFor("dispute", d.status) + '</td><td class="right nowrap">' + money(d.claimed_amount) +
              '</td><td class="small">' + esc((d.reason || "").slice(0, 90)) + '</td><td class="small">' + esc(d.resolution_note || "—") + "</td></tr>").join(""))
        : emptyState("Aucun litige", "Aucun technicien n'a contesté de commission.")) + "</div>";

    html += '<div class="notice" style="margin-top:14px"><b>Modifier les taux :</b> cela se fait dans <a href="#/settings">Paramètres</a>. ' +
      "Chaque changement exige un motif, est comparé avant/après et inscrit au journal d'administration.</div>";

    view.innerHTML = html;
  };

  /* =====================================================================
     VUE — ABONNEMENTS & MISE EN AVANT
     ===================================================================== */
  VIEWS.subscriptions = async function (view) {
    const results = await Promise.all([
      rest.select("technician_entitlements", qs({ select: "id,technician_id,kind,source,payment_id,amount,days,starts_at,expires_at,status,created_at", order: "created_at.desc", limit: 200 })),
      rest.select("technicians", qs({ select: "id,name,city,verified,premium_until,featured_until,available", order: "premium_until.desc.nullslast", limit: 200 })),
      rest.select("payments", qs({ select: "id,uid,type,amount,status,created_at,verified_at,days", type: "in.(subscription,boost)", order: "created_at.desc", limit: 100 })),
      rest.select("settings", qs({ id: eq("monetization"), select: "premium_price,premium_days,boost_price,boost_days,premium_enabled,boost_enabled,store_iap_enabled,allow_in_app_digital_saspay" }))
    ]);
    const ents = results[0].data || [];
    const techs = results[1].data || [];
    const pays = results[2].data || [];
    const s = (results[3].data || [])[0] || {};
    const names = await profilesMap(techs.map((t) => t.id).concat(pays.map((p) => p.uid)));

    const now = Date.now();
    const activeSubs = ents.filter((e) => e.kind === "subscription" && e.status === "active" && new Date(e.expires_at).getTime() > now);
    const expiredSubs = ents.filter((e) => e.kind === "subscription" && (e.status !== "active" || new Date(e.expires_at).getTime() <= now));
    const activeBoosts = ents.filter((e) => e.kind === "boost" && e.status === "active" && new Date(e.expires_at).getTime() > now);
    const revenue = pays.filter((p) => String(p.status).toUpperCase() === "SUCCESS").reduce((a, p) => a + Number(p.amount || 0), 0);

    let html = '<div class="cards">' +
      statCard("Abonnements actifs", nfmt(activeSubs.length), nfmt(expiredSubs.length) + " expiré(s)", "ok") +
      statCard("Mises en avant actives", nfmt(activeBoosts.length), "Techniciens en tête de liste", "accent") +
      statCard("Revenus services payants", money(revenue), nfmt(pays.filter((p) => String(p.status).toUpperCase() === "SUCCESS").length) + " achat(s) confirmé(s)", "ok", "sm") +
      statCard("Tarifs serveur", money(s.premium_price) + " / " + money(s.boost_price), (s.premium_days || 0) + " j premium · " + (s.boost_days || 0) + " j boost", "", "sm") +
      "</div>";

    html += '<div class="card" style="margin-top:14px"><div class="card-body"><div class="notice warn"><b>Conformité boutiques :</b> ' +
      "les fonctionnalités numériques (abonnement Premium, mise en avant) ne doivent pas être vendues via un paiement contournant Google Play / App Store dans l'application mobile. " +
      "État serveur actuel : <span class=\"mono\">store_iap_enabled = " + esc(String(s.store_iap_enabled)) + "</span>, " +
      "<span class=\"mono\">allow_in_app_digital_saspay = " + esc(String(s.allow_in_app_digital_saspay)) + "</span>. " +
      "L'achat se fait donc hors application (portail web / SasPay), ce qui est conforme. Cette console ne fait qu'afficher les droits achetés ; elle n'encaisse rien.</div></div></div>";

    html += '<div class="section-title"><h2>Techniciens Premium & mis en avant</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (techs.length
        ? tableWrap(["Technicien", "Premium jusqu\'au", "Mise en avant jusqu\'au", "État"],
            techs.map((t) => {
              const prem = t.premium_until && new Date(t.premium_until).getTime() > now;
              const feat = t.featured_until && new Date(t.featured_until).getTime() > now;
              return '<tr><td><b>' + esc(t.name || uidShort(t.id)) + '</b><div class="small muted">' + esc(t.city || "") + "</div></td>" +
                "<td>" + (prem ? '<span class="badge badge-ok">actif</span> ' + esc(dshort(t.premium_until)) : '<span class="muted small">—</span>') + "</td>" +
                "<td>" + (feat ? '<span class="badge badge-info">active</span> ' + esc(dshort(t.featured_until)) : '<span class="muted small">—</span>') + "</td>" +
                "<td>" + (prem || feat ? '<span class="badge badge-ok">Payant actif</span>' : '<span class="badge badge-neutral">Standard</span>') + "</td></tr>";
            }).join(""))
        : emptyState("Aucun technicien")) + "</div>";

    html += '<div class="section-title"><h2>Droits achetés (historique)</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (ents.length
        ? tableWrap(["Achat", "Technicien", "Type", "Source", { label: "Montant", align: "right" }, "Du", "Au", "Statut"],
            ents.map((e) => '<tr><td class="small nowrap">' + esc(dshort(e.created_at)) + "</td><td>" + esc((names[e.technician_id] && names[e.technician_id].name) || uidShort(e.technician_id)) +
              "</td><td>" + badgeFor("payType", e.kind === "subscription" ? "subscription" : "boost") + '</td><td class="small">' + esc(e.source) +
              '</td><td class="right nowrap">' + money(e.amount) + '</td><td class="small nowrap">' + esc(dshort(e.starts_at)) +
              '</td><td class="small nowrap">' + esc(dshort(e.expires_at)) + '</td><td><span class="badge badge-' +
              (e.status === "active" ? "ok" : e.status === "revoked" ? "bad" : "neutral") + '">' + esc(e.status) + "</span></td></tr>").join(""))
        : emptyState("Aucun droit acheté", "Les achats Premium / boost confirmés apparaîtront ici.")) + "</div>";

    html += '<div class="section-title"><h2>Paiements d\'abonnement et de mise en avant</h2><div class="line"></div></div>';
    html += '<div class="card pad0">' +
      (pays.length
        ? tableWrap(["Date", "Technicien", "Type", { label: "Montant", align: "right" }, "Statut", "Vérifié le"],
            pays.map((p) => '<tr class="clickable" data-payment="' + esc(p.id) + '"><td class="small nowrap">' + esc(dshort(p.created_at)) + "</td><td>" +
              esc((names[p.uid] && names[p.uid].name) || uidShort(p.uid)) + "</td><td>" + badgeFor("payType", p.type) +
              '</td><td class="right nowrap">' + money(p.amount) + "</td><td>" + badgeFor("payment", String(p.status).toUpperCase()) +
              '</td><td class="small nowrap">' + esc(p.verified_at ? dshort(p.verified_at) : "—") + "</td></tr>").join(""))
        : emptyState("Aucun paiement", "Aucun achat Premium / boost enregistré.")) + "</div>";

    view.innerHTML = html;
    $$("[data-payment]", view).forEach((tr) => { tr.onclick = () => openPaymentDrawer(tr.getAttribute("data-payment")); });
  };


  /* =====================================================================
     VUE — PARAMÈTRES (réglages monétisation + administrateurs autorisés)
     ===================================================================== */
  VIEWS.settings = async function (view) {
    const results = await Promise.all([
      rest.select("settings", qs({ id: eq("monetization"), select: "*" })),
      rest.rpc("admin_list_admins")
    ]);
    const s = (results[0].data || [])[0] || {};
    const admins = Array.isArray(results[1].data) ? results[1].data : [];
    const selfEmail = (state.profile && state.profile.email) || "";

    let html = "";

    /* --- Monétisation --- */
    html += '<div class="card"><div class="card-head"><h3>Réglages de monétisation</h3><div class="grow"></div>' +
      '<span class="small muted">dernière modification : ' + esc(dt(s.updated_at)) + "</span></div><div class=\"card-body\">";
    html += '<div class="grid-2">';
    html += '<form id="monetForm">';
    html += '<label class="field"><span>Taux de commission standard (0 – 30 %)</span>' +
      '<input class="input" id="fCommission" type="number" step="0.005" min="0" max="0.3" value="' + esc(s.commission_rate) + '" /></label>';
    html += '<label class="field"><span>Taux commission Premium (≤ taux standard)</span>' +
      '<input class="input" id="fPremiumRate" type="number" step="0.005" min="0" max="0.3" value="' + esc(s.premium_commission_rate) + '" /></label>';
    html += '<label class="field"><span>Plafond de dette technicien (FCFA)</span>' +
      '<input class="input" id="fDebt" type="number" step="500" min="0" value="' + esc(s.debt_limit) + '" /></label>';
    html += '<label class="field"><span>Prix abonnement Premium (FCFA)</span>' +
      '<input class="input" id="fPremiumPrice" type="number" step="100" min="100" value="' + esc(s.premium_price) + '" /></label>';
    html += '<label class="field"><span>Durée Premium (jours)</span>' +
      '<input class="input" id="fPremiumDays" type="number" step="1" min="1" value="' + esc(s.premium_days) + '" /></label>';
    html += '<label class="field"><span>Prix mise en avant (FCFA)</span>' +
      '<input class="input" id="fBoostPrice" type="number" step="100" min="100" value="' + esc(s.boost_price) + '" /></label>';
    html += '<label class="field"><span>Durée mise en avant (jours)</span>' +
      '<input class="input" id="fBoostDays" type="number" step="1" min="1" value="' + esc(s.boost_days) + '" /></label>';
    html += '<label class="flex" style="margin:6px 0"><input type="checkbox" id="fPremiumEnabled"' + (s.premium_enabled ? " checked" : "") + ' /> <span class="small">Abonnement Premium activé</span></label>';
    html += '<label class="flex" style="margin:6px 0"><input type="checkbox" id="fBoostEnabled"' + (s.boost_enabled ? " checked" : "") + ' /> <span class="small">Mise en avant activée</span></label>';
    html += '<label class="flex" style="margin:6px 0"><input type="checkbox" id="fPartial"' + (s.allow_partial_commission_settlement ? " checked" : "") + ' /> <span class="small">Autoriser le règlement partiel de commission</span></label>';
    html += '<label class="field" style="margin-top:10px"><span>Motif du changement (obligatoire)</span>' +
      '<textarea class="textarea" id="fNote" placeholder="Ex. : passage négocié à 6 % validé par la direction le 27/11"></textarea></label>';
    html += '<button class="btn" type="submit" id="saveMonet">Enregistrer et journaliser</button>';
    html += "</form>";
    html += '<div><dl class="kv">' +
      "<dt>Taux commission</dt><dd>" + pct(s.commission_rate) + "</dd>" +
      "<dt>Taux Premium</dt><dd>" + pct(s.premium_commission_rate) + "</dd>" +
      "<dt>Plafond dette</dt><dd>" + money(s.debt_limit) + "</dd>" +
      "<dt>Prix Premium</dt><dd>" + money(s.premium_price) + " / " + esc(s.premium_days) + " j</dd>" +
      "<dt>Prix mise en avant</dt><dd>" + money(s.boost_price) + " / " + esc(s.boost_days) + " j</dd>" +
      "<dt>Version CGU</dt><dd>" + esc(s.cgu_version || "—") + " <span class=\"small muted\">(" + esc(dshort(s.cgu_updated_at)) + ")</span></dd>" +
      "<dt>IAP boutique</dt><dd>" + (s.store_iap_enabled ? "activé" : "désactivé") + "</dd>" +
      "<dt>SasPay in-app</dt><dd>" + (s.allow_in_app_digital_saspay ? "autorisé" : "non autorisé") + "</dd>" +
      "</dl>";
    html += '<div class="notice warn" style="margin-top:12px">Ces valeurs sont lues par l\'application mobile et par les Edge Functions. Toute modification est horodatée avec avant/après et l\'auteur dans le journal d\'administration. Aucune commission passée n\'est recalculée.</div>';
    html += '<hr class="sep" /><label class="field"><span>Version des CGU publiée</span>' +
      '<input class="input" id="fCgu" type="text" value="' + esc(s.cgu_version || "") + '" maxlength="20" /></label>' +
      '<button class="btn btn-ghost btn-sm" type="button" id="saveCgu">Publier cette version</button></div>';
    html += "</div></div></div>";

    /* --- Administrateurs --- */
    html += '<div class="card"><div class="card-head"><h3>Administrateurs autorisés</h3><div class="grow"></div><span class="small muted">' + admins.length + " entrée(s)</span></div>";
    html += '<div class="card-body">';
    html += '<div class="notice" style="margin-bottom:14px"><b>Double verrou :</b> pour être administrateur, un compte doit être dans la liste blanche <span class="mono">admin_allowlist</span> ' +
      "ET avoir le rôle <span class=\"mono\">admin</span>. La liste n'est pas lisible en direct par le navigateur (RLS sans politique) : elle passe par des fonctions serveur. " +
      "Impossible de s'ajouter soi-même, de se retirer soi-même, ou de supprimer le dernier administrateur.</div>";
    html += tableWrap(["E-mail", "Compte lié", "Rôle", "Depuis", ""],
      admins.map((a) => '<tr><td><b>' + esc(a.email) + "</b>" + (a.is_self ? ' <span class="badge badge-info">vous</span>' : "") + "</td>" +
        "<td>" + (a.has_account ? '<span class="badge badge-ok">Oui</span>' : '<span class="badge badge-warn">Pas encore inscrit</span>') + "</td>" +
        "<td>" + badgeFor("role", a.role) + '</td><td class="small nowrap">' + esc(a.created_at ? dshort(a.created_at) : "—") + "</td>" +
        '<td class="right">' + (a.is_self ? '<span class="small muted">—</span>' : '<button class="btn btn-ghost btn-sm" type="button" data-revoke="' + esc(a.email) + '">Retirer</button>') + "</td></tr>").join(""),
      { emptyTitle: "Liste vide", emptyText: "Aucun administrateur autorisé." });
    html += '<hr class="sep" /><div class="inline-form">' +
      '<label class="field" style="margin:0;flex:1 1 240px"><span>Ajouter un administrateur (adresse e-mail)</span>' +
      '<input class="input" id="fAdminEmail" type="email" placeholder="prenom.nom@exemple.com" /></label>' +
      '<button class="btn" type="button" id="grantAdmin">Autoriser</button></div>';
    html += '<div class="small muted" style="margin-top:8px">Si le compte existe déjà, il reçoit immédiatement le rôle ; sinon le rôle sera attribué dès la création de son profil.</div>';
    html += "</div></div>";

    /* --- Contexte technique --- */
    html += '<div class="card"><div class="card-head"><h3>Contexte technique</h3></div><div class="card-body"><dl class="kv">' +
      "<dt>Projet Supabase</dt><dd class=\"mono\">ymrrjhxzuvjpgnjebnnm</dd>" +
      "<dt>Clé utilisée</dt><dd>publishable (publique) — aucune clé service_role dans le navigateur</dd>" +
      "<dt>Session</dt><dd>JWT de votre compte administrateur, renouvelé automatiquement, stocké en sessionStorage</dd>" +
      "<dt>Vérification côté serveur</dt><dd>RLS + <span class=\"mono\">is_admin()</span> + <span class=\"mono\">SECURITY DEFINER</span></dd>" +
      "</dl></div></div>";

    view.innerHTML = html;

    $("#saveMonet", view).onclick = async (ev) => {
      ev.preventDefault();
      const note = $("#fNote").value.trim();
      if (note.length < 5) { toast("Un motif d'au moins 5 caractères est requis (traçabilité).", "bad", "Motif requis"); return; }
      const changes = {};
      const put = (key, el, parser) => {
        const raw = el.value;
        const val = parser ? parser(raw) : raw;
        if (String(val) !== String(s[key]) && !(Number.isNaN(val))) changes[key] = val;
      };
      put("commission_rate", $("#fCommission", view), Number);
      put("premium_commission_rate", $("#fPremiumRate", view), Number);
      put("debt_limit", $("#fDebt", view), (v) => parseInt(v, 10));
      put("premium_price", $("#fPremiumPrice", view), (v) => parseInt(v, 10));
      put("premium_days", $("#fPremiumDays", view), (v) => parseInt(v, 10));
      put("boost_price", $("#fBoostPrice", view), (v) => parseInt(v, 10));
      put("boost_days", $("#fBoostDays", view), (v) => parseInt(v, 10));
      if ($("#fPremiumEnabled", view).checked !== !!s.premium_enabled) changes.premium_enabled = $("#fPremiumEnabled", view).checked;
      if ($("#fBoostEnabled", view).checked !== !!s.boost_enabled) changes.boost_enabled = $("#fBoostEnabled", view).checked;
      if ($("#fPartial", view).checked !== !!s.allow_partial_commission_settlement) changes.allow_partial_commission_settlement = $("#fPartial", view).checked;

      if (!Object.keys(changes).length) { toast("Aucun changement détecté.", "", "Inutile"); return; }
      const ok = await modal({
        title: "Confirmer la modification des réglages",
        message: Object.keys(changes).map((k) => k + " : " + s[k] + " → " + changes[k]).join("\n"),
        confirmLabel: "Appliquer et journaliser"
      });
      if (!ok) return;
      const btn = $("#saveMonet", view);
      btn.disabled = true;
      try {
        await rest.rpc("admin_update_monetization", { p_changes: changes, p_note: note });
        toast("Réglages enregistrés et journalisés.", "ok");
        route();
      } catch (e) { toast(e.message, "bad", "Refusé par le serveur"); btn.disabled = false; }
    };

    $("#saveCgu", view).onclick = async () => {
      const version = $("#fCgu", view).value.trim();
      if (version.length < 4) { toast("Version invalide.", "bad"); return; }
      const note = await modal({ title: "Publier la version " + version + " des CGU ?", message: "Les nouveaux comptes devront accepter cette version. L'ancienne reste lisible dans le journal.", field: { label: "Motif", placeholder: "Ex. : mise à jour des conditions de commission" }, confirmLabel: "Publier" });
      if (note === null) return;
      try {
        await rest.rpc("admin_set_cgu_version", { p_version: version, p_note: note || null });
        toast("Version CGU publiée.", "ok");
        route();
      } catch (e) { toast(e.message, "bad"); }
    };

    $("#grantAdmin", view).onclick = async () => {
      const email = $("#fAdminEmail", view).value.trim();
      if (!email) { toast("Adresse e-mail requise.", "bad"); return; }
      if (email.toLowerCase() === selfEmail.toLowerCase()) { toast("Vous ne pouvez pas vous ajouter vous-même.", "bad", "Refusé"); return; }
      const reason = await modal({
        title: "Autoriser " + email + " ?",
        message: "Ce compte pourra accéder à toutes les données et actions d'administration. L'ajout est journalisé et daté.",
        field: { label: "Motif (facultatif)", placeholder: "Ex. : nomination du responsable opérations" },
        confirmLabel: "Autoriser"
      });
      if (reason === null) return;
      try {
        await rest.rpc("admin_grant_admin", { p_email: email, p_reason: reason || null });
        toast("Administrateur autorisé.", "ok");
        route();
      } catch (e) { toast(e.message, "bad", "Refusé"); }
    };

    $$("[data-revoke]", view).forEach((btn) => {
      btn.onclick = async () => {
        const email = btn.getAttribute("data-revoke");
        const reason = await modal({
          title: "Retirer les droits de " + email + " ?",
          message: "La liste blanche et le rôle admin sont retirés. Le refus est automatique s'il s'agit de vous-même ou du dernier administrateur.",
          field: { label: "Motif (facultatif)" },
          confirmLabel: "Retirer",
          danger: true
        });
        if (reason === null) return;
        try {
          await rest.rpc("admin_revoke_admin", { p_email: email, p_reason: reason || null });
          toast("Droits retirés.", "ok");
          route();
        } catch (e) { toast(e.message, "bad", "Refusé"); }
      };
    });
  };

  /* =====================================================================
     VUE — JOURNAL D'ADMINISTRATION
     ===================================================================== */
  const journalUi = { action: "", page: 0, per: 40 };

  VIEWS.journal = async function (view) {
    view.innerHTML =
      '<div class="card"><div class="card-head"><div class="filters">' +
        '<input class="input input-sm search" id="jSearch" placeholder="Rechercher : action, e-mail, cible…" />' +
        '<select class="select select-sm" id="jAction"><option value="">Toutes les actions</option></select>' +
      '</div><div class="grow"></div><span class="small muted" id="jCount"></span></div><div id="jTable"></div></div>' +
      '<div class="notice" style="margin-top:14px"><b>Journal immuable :</b> la table <span class="mono">admin_actions</span> refuse toute modification et toute suppression ' +
      "(trigger serveur). Seuls les administrateurs peuvent le lire. Chaque entrée contient l'auteur, l'horodatage, la cible et, pour les réglages, les valeurs avant/après.</div>";
    $("#jSearch").oninput = debounce(() => { journalUi.q = $("#jSearch").value.trim(); journalUi.page = 0; loadJournal(); }, 320);
    $("#jAction").onchange = () => { journalUi.action = $("#jAction").value; journalUi.page = 0; loadJournal(); };
    await loadJournal();
  };

  async function loadJournal() {
    const box = $("#jTable");
    if (!box) return;
    box.innerHTML = emptyState("Chargement…");
    const f = ["select=id,actor_id,actor_email,action,target_type,target_id,payload,note,created_at", "order=created_at.desc", "limit=" + journalUi.per, "offset=" + journalUi.page * journalUi.per];
    if (journalUi.action) f.push("action=" + eq(journalUi.action));
    if (journalUi.q) {
      const term = sanitizeTerm(journalUi.q);
      f.push("or=(action.ilike.*" + term + "*,actor_email.ilike.*" + term + "*,target_id.ilike.*" + term + "*,note.ilike.*" + term + "*)");
    }
    try {
      const res = await rest.select("admin_actions", f.join("&"));
      const rows = res.data || [];
      const total = res.total === null ? rows.length : res.total;
      $("#jCount").textContent = nfmt(total) + " entrée(s)";

      const sel = $("#jAction");
      const actions = Array.from(new Set(rows.map((r) => r.action)));
      if (sel.options.length <= 1) {
        actions.forEach((a) => { const o = document.createElement("option"); o.value = a; o.textContent = a; sel.appendChild(o); });
      }

      box.innerHTML = rows.length
        ? tableWrap(["Horodatage", "Action", "Auteur", "Cible", "Détail"],
            rows.map((r) => '<tr><td class="small nowrap">' + esc(dt(r.created_at)) + "</td><td><b>" + esc(r.action) + "</b></td><td class=\"small\">" + esc(r.actor_email || uidShort(r.actor_id)) +
              '</td><td class="small">' + esc((r.target_type || "—") + " " + uidShort(r.target_id)) + '</td><td class="small">' + detailCell(r) + "</td></tr>").join(""))
        : emptyState("Journal vide", "Les décisions prises dans cette console et dans l'application (KYC) s'inscriront ici.");

      box.appendChild(pager(total, journalUi.page, journalUi.per, (p) => { journalUi.page = p; loadJournal(); }));
    } catch (e) {
      box.innerHTML = emptyState("Erreur de chargement", e.message);
    }
  }

  function detailCell(row) {
    if (row.note) return esc(row.note);
    const p = row.payload || {};
    if (p.before !== undefined && p.after !== undefined) {
      const keys = Object.keys(p.after).filter((k) => JSON.stringify(p.before[k]) !== JSON.stringify(p.after[k]));
      return keys.slice(0, 4).map((k) => esc(k) + " : " + esc(String(p.before[k])) + " → " + esc(String(p.after[k]))).join("<br>") || esc("Aucun écart");
    }
    if (p.decision) return esc("Décision " + p.decision);
    if (p.statusAtRequest) return esc("Statut à la demande : " + p.statusAtRequest);
    if (p.blockedAfter !== undefined) return esc("Bloqué : " + p.blockedBefore + " → " + p.blockedAfter);
    if (p.before !== undefined) return esc("Avant : " + String(p.before));
    return '<span class="muted">—</span>';
  }

  /* =====================================================================
     DÉMARRAGE
     ===================================================================== */
  (function boot() {
    $("#loginForm").addEventListener("submit", async (ev) => {
      ev.preventDefault();
      const email = $("#loginEmail").value.trim();
      const password = $("#loginPassword").value;
      const btn = $("#loginSubmit");
      const errBox = $("#loginError");
      errBox.classList.add("hidden");
      if (!email || !password) return;
      btn.disabled = true;
      btn.textContent = "Connexion…";
      try {
        const res = await fetch(SUPABASE_URL + "/auth/v1/token?grant_type=password", {
          method: "POST",
          headers: { apikey: SUPABASE_KEY, "Content-Type": "application/json" },
          body: JSON.stringify({ email: email, password: password })
        });
        const data = await readBody(res);
        if (!res.ok || !data || !data.access_token) {
          const msg = (data && (data.error_description || data.msg || data.message)) || "Identifiants refusés.";
          throw new Error(/invalid/i.test(msg) ? "E-mail ou mot de passe incorrect." : msg);
        }
        $("#loginPassword").value = "";
        await completeLogin(data);
      } catch (e) {
        errBox.textContent = e.message || "Connexion impossible.";
        errBox.classList.remove("hidden");
      } finally {
        btn.disabled = false;
        btn.textContent = "Se connecter";
      }
    });

    $("#logoutBtn").onclick = () => logout("");
    $("#logoutLink").onclick = (ev) => { ev.preventDefault(); logout(""); };
    $("#refreshBtn").onclick = async () => {
      await refreshStats(true);
      route();
      toast("Données actualisées.", "", "Actualisé");
    };
    window.addEventListener("hashchange", route);
    document.addEventListener("keydown", (ev) => { if (ev.key === "Escape") closeOverlay(); });

    // Restauration de session
    (async function restore() {
      const raw = store.get(SESSION_KEY);
      if (!raw) { showLogin(""); return; }
      try {
        state.session = JSON.parse(raw);
      } catch (e) { showLogin(""); return; }
      const ok = await ensureFresh(30);
      if (!ok) { showLogin("Session expirée, merci de vous reconnecter."); return; }
      try {
        const profile = await loadProfile();
        if (!profile) { showLogin(""); return; }
        state.profile = profile;
        if (profile.role !== "admin" || profile.blocked) {
          showLogin("Accès refusé : rôle administrateur requis.");
          return;
        }
        await enterApp();
      } catch (e) {
        showLogin("");
      }
    })();
  })();


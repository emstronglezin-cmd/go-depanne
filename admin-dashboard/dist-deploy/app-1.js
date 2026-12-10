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

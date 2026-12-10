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


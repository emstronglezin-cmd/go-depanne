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


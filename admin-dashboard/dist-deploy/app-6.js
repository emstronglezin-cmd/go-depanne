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


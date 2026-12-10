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

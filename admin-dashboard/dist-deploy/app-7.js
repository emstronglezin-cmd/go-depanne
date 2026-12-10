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


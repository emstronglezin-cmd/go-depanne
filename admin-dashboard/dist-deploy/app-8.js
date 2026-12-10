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

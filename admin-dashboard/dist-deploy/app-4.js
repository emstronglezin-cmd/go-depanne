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


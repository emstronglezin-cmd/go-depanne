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


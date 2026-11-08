const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret, defineString } = require("firebase-functions/params");
const { setGlobalOptions } = require("firebase-functions/v2");
const admin = require("firebase-admin");
const crypto = require("crypto");
const { commissionOf, technicianNet, toSaspayAmount, parseAmount } = require("./money");
const { saspayRequest, SasPayError } = require("./saspay");

admin.initializeApp();
setGlobalOptions({ region: "europe-west1", maxInstances: 20 });

const db = admin.firestore();
const saspayKey = defineSecret("SASPAY_API_KEY");
const saspayWebhook = defineSecret("SASPAY_WEBHOOK_SECRET");
const adminEmails = defineString("ADMIN_EMAILS", { default: "" });
const BF_COUNTRY_ID = "7f470804-76cf-4c28-b845-6bc12932929b";

function requireAuth(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Connectez-vous pour continuer.");
  return request.auth.uid;
}

async function loadUser(uid) {
  const snap = await db.collection("users").doc(uid).get();
  if (!snap.exists) throw new HttpsError("failed-precondition", "Profil incomplet.");
  return { id: uid, ...snap.data() };
}

async function assertNotBlocked(uid) {
  const user = await loadUser(uid);
  if (user.blocked === true) throw new HttpsError("permission-denied", "Compte suspendu.");
  return user;
}

async function isAdmin(uid) {
  const user = await loadUser(uid);
  return user.role === "admin" && user.blocked !== true;
}

async function requireAdmin(uid) {
  if (!(await isAdmin(uid))) {
    throw new HttpsError("permission-denied", "Réservé à l’administration.");
  }
}

async function settings() {
  const snap = await db.collection("settings").doc("monetization").get();
  const data = snap.data() || {};
  return {
    commissionRate: Number(data.commissionRate ?? 0.1),
    premiumCommissionRate: Number(data.premiumCommissionRate ?? 0.07),
    premiumPrice: Number(data.premiumPrice ?? 5000),
    boostPrice: Number(data.boostPrice ?? 2000),
    boostDays: Number(data.boostDays ?? 7),
    premiumDays: Number(data.premiumDays ?? 30),
    debtLimit: Number(data.debtLimit ?? 15000),
    allowInAppDigitalSaspay: data.allowInAppDigitalSaspay === true,
  };
}

function distanceKm(lat1, lng1, lat2, lng2) {
  const rad = (deg) => (deg * Math.PI) / 180;
  const dLat = rad(lat2 - lat1);
  const dLng = rad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2
    + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function splitName(name) {
  const parts = String(name || "Client Go").trim().split(/\s+/);
  return {
    first: parts[0] || "Client",
    last: parts.slice(1).join(" ") || "GoDepanne",
  };
}

function normalizePhone(raw) {
  let value = String(raw || "").replace(/[\s.\-()]/g, "");
  if (value.startsWith("00226")) value = `+226${value.slice(5)}`;
  if (value.startsWith("226") && !value.startsWith("+")) value = `+${value}`;
  if (value.startsWith("0") && value.length === 9) value = `+226${value.slice(1)}`;
  if (/^\d{8}$/.test(value)) value = `+226${value}`;
  return value;
}

function apiKey() {
  const key = saspayKey.value();
  if (!key) throw new HttpsError("failed-precondition", "Clé SasPay absente du serveur.");
  return key;
}

function paidEnough(verified, expected) {
  const seen = parseAmount(
    verified.requested_amount || verified.amount || verified.net_amount,
  );
  return String(verified.status || "").toUpperCase() === "SUCCESS" && seen >= expected;
}

async function applySuccess(paymentId, verified) {
  const paymentRef = db.collection("payments").doc(paymentId);
  await db.runTransaction(async (tx) => {
    const paySnap = await tx.get(paymentRef);
    if (!paySnap.exists || paySnap.get("status") === "SUCCESS") return;
    const pay = paySnap.data();
    if (!paidEnough(verified, pay.amount)) {
      throw new HttpsError("failed-precondition", "Le montant confirmé ne correspond pas.");
    }
    let missionSnap = null;
    if (pay.missionId) {
      missionSnap = await tx.get(db.collection("missions").doc(pay.missionId));
    }
    const techId = pay.type === "subscription" || pay.type === "boost"
      ? pay.uid
      : missionSnap?.get("technicianId");
    if (techId) await tx.get(db.collection("technicians").doc(techId));

    tx.update(paymentRef, {
      status: "SUCCESS",
      saspayStatus: verified.status || "SUCCESS",
      reference: verified.reference || null,
      verifiedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    if (pay.type === "mission_full" && missionSnap?.exists) {
      tx.update(missionSnap.ref, {
        paymentStatus: "paid",
        paymentMethod: "saspay",
        commissionAmount: pay.commissionAmount,
        commissionPaid: true,
        payoutStatus: "pending",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      if (techId) {
        tx.set(db.collection("technicians").doc(techId), {
          totalEarnings: admin.firestore.FieldValue.increment(pay.technicianNet || 0),
        }, { merge: true });
      }
      tx.set(db.collection("stats").doc("global"), {
        revenueXof: admin.firestore.FieldValue.increment(pay.commissionAmount || 0),
      }, { merge: true });
    }

    if (pay.type === "commission" && missionSnap?.exists) {
      tx.update(missionSnap.ref, {
        commissionPaid: true,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      if (techId) {
        tx.set(db.collection("technicians").doc(techId), {
          commissionDue: admin.firestore.FieldValue.increment(-(pay.amount || 0)),
        }, { merge: true });
      }
      tx.set(db.collection("stats").doc("global"), {
        revenueXof: admin.firestore.FieldValue.increment(pay.amount || 0),
      }, { merge: true });
    }

    if (pay.type === "subscription") {
      const until = admin.firestore.Timestamp.fromMillis(Date.now() + pay.days * 86400000);
      tx.set(db.collection("technicians").doc(pay.uid), {
        premiumUntil: until,
        commissionRate: pay.premiumRate,
      }, { merge: true });
      tx.set(db.collection("stats").doc("global"), {
        revenueXof: admin.firestore.FieldValue.increment(pay.amount || 0),
      }, { merge: true });
    }

    if (pay.type === "boost") {
      const until = admin.firestore.Timestamp.fromMillis(Date.now() + pay.days * 86400000);
      tx.set(db.collection("technicians").doc(pay.uid), {
        featuredUntil: until,
      }, { merge: true });
      tx.set(db.collection("stats").doc("global"), {
        revenueXof: admin.firestore.FieldValue.increment(pay.amount || 0),
      }, { merge: true });
    }
  });
}

async function verifyStoredPayment(payment) {
  const key = apiKey();
  if (payment.saspayPaymentId) {
    return saspayRequest(key, "GET", `/payments/${payment.saspayPaymentId}/verify/`);
  }
  if (payment.saspaySessionId) {
    const status = await saspayRequest(
      key,
      "GET",
      `/checkout-sessions/${payment.saspaySessionId}/status/`,
    );
    if (status.transaction_id && String(status.transaction_status).toUpperCase() === "SUCCESS") {
      const verified = await saspayRequest(key, "GET", `/payments/${status.transaction_id}/verify/`);
      return { ...verified, id: verified.id || status.transaction_id };
    }
    return status;
  }
  throw new HttpsError("failed-precondition", "Aucun identifiant SasPay à vérifier.");
}

async function notify(token, title, body, missionId) {
  if (!token) return;
  try {
    await admin.messaging().send({
      token,
      notification: { title, body },
      data: { missionId: missionId || "", type: "mission" },
      android: {
        priority: "high",
        notification: { channelId: "missions", sound: "default" },
      },
      apns: { payload: { aps: { sound: "default" } } },
    });
  } catch (error) {
    console.error("fcm", error.message);
  }
}

const callableSecrets = { secrets: [saspayKey], region: "europe-west1" };

exports.listPaymentNetworks = onCall(callableSecrets, async (request) => {
  requireAuth(request);
  const key = apiKey();
  try {
    const rates = await saspayRequest(key, "GET", "/pricing/my-rates/");
    const rows = Array.isArray(rates) ? rates : rates.results || [];
    const networks = rows
      .filter((row) => row.country_code === "BF" && row.payin && row.payin.available)
      .map((row) => ({
        code: row.network_code,
        name: row.network_name,
        otpRequired: row.payin.otp_required === true,
        otpInstructions: row.payin.otp_instructions || "",
      }));
    if (networks.length) return { networks };
  } catch (error) {
    console.error("rates", error.message);
  }
  const listed = await saspayRequest(key, "GET", "/networks/?page=1&page_size=100");
  const results = listed.results || [];
  return {
    networks: results
      .filter((row) => row.country === BF_COUNTRY_ID && row.is_active !== false)
      .map((row) => ({
        code: row.code,
        name: row.name,
        otpRequired: false,
        otpInstructions: "",
      })),
  };
});

exports.createPayment = onCall(callableSecrets, async (request) => {
  const uid = requireAuth(request);
  const user = await assertNotBlocked(uid);
  const config = await settings();
  const type = request.data?.type;
  const method = request.data?.method === "softpay" ? "softpay" : "checkout";
  if (!["mission_full", "commission", "subscription", "boost"].includes(type)) {
    throw new HttpsError("invalid-argument", "Type de paiement inconnu.");
  }
  if ((type === "subscription" || type === "boost") && !config.allowInAppDigitalSaspay) {
    throw new HttpsError(
      "failed-precondition",
      "Ce pack numérique se vend via le store, pas via SasPay, tant que l’option n’est pas activée.",
    );
  }

  let amount = 0;
  let mission = null;
  let commissionAmount = 0;
  let net = 0;
  let rate = config.commissionRate;
  let days = 0;
  if (type === "mission_full" || type === "commission") {
    const missionId = request.data?.missionId;
    if (!missionId) throw new HttpsError("invalid-argument", "Mission manquante.");
    const snap = await db.collection("missions").doc(missionId).get();
    if (!snap.exists) throw new HttpsError("not-found", "Mission introuvable.");
    mission = { id: snap.id, ...snap.data() };
    const participant = mission.clientId === uid || mission.technicianId === uid;
    if (!participant) throw new HttpsError("permission-denied", "Cette mission ne vous concerne pas.");
    if (mission.status !== "completed") {
      throw new HttpsError("failed-precondition", "L’intervention doit être terminée avant le paiement.");
    }
    const price = Number(mission.agreedPrice || mission.indicativePrice || 0);
    const tech = mission.technicianId
      ? (await db.collection("technicians").doc(mission.technicianId).get()).data() || {}
      : {};
    rate = tech.premiumUntil && tech.premiumUntil.toDate() > new Date()
      ? config.premiumCommissionRate
      : config.commissionRate;
    commissionAmount = commissionOf(price, rate);
    net = technicianNet(price, rate);
    amount = type === "commission" ? commissionAmount : price;
    if (type === "mission_full" && mission.clientId !== uid) {
      throw new HttpsError("permission-denied", "Seul le client règle l’intervention.");
    }
    if (type === "commission" && mission.technicianId !== uid) {
      throw new HttpsError("permission-denied", "Seul le dépanneur règle la commission.");
    }
    if (mission.paymentStatus === "paid" && type === "mission_full") {
      throw new HttpsError("already-exists", "Cette intervention est déjà payée.");
    }
  } else if (type === "subscription") {
    if (user.role !== "technician") throw new HttpsError("permission-denied", "Réservé aux dépanneurs.");
    amount = config.premiumPrice;
    days = config.premiumDays;
  } else {
    if (user.role !== "technician") throw new HttpsError("permission-denied", "Réservé aux dépanneurs.");
    amount = config.boostPrice;
    days = config.boostDays;
  }

  const paymentRef = db.collection("payments").doc();
  const idempotencyKey = crypto.randomUUID();
  const names = splitName(user.name);
  const phone = normalizePhone(request.data?.phone || user.phone || "");
  await paymentRef.set({
    uid,
    type,
    missionId: mission?.id || null,
    amount,
    currency: "XOF",
    commissionAmount,
    technicianNet: net,
    premiumRate: config.premiumCommissionRate,
    days,
    status: "PENDING",
    method,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  try {
    let result;
    if (method === "softpay") {
      if (!/^(\+226)\d{8}$/.test(phone)) {
        throw new HttpsError("invalid-argument", "Numéro burkinabè invalide.");
      }
      if (!request.data?.network) {
        throw new HttpsError("invalid-argument", "Choisissez un réseau Mobile Money.");
      }
      const payload = {
        amount: toSaspayAmount(amount),
        currency: "XOF",
        country: "BF",
        network: request.data.network,
        description: `Go Depanne ${paymentRef.id}`,
        customer: {
          email: user.email || `client+${uid}@godepanne.bf`,
          first_name: names.first,
          last_name: names.last,
          phone,
        },
        metadata: { paymentId: paymentRef.id, type },
      };
      if (request.data?.otp) payload.otp = String(request.data.otp);
      result = await saspayRequest(apiKey(), "POST", "/payments/softpay/", payload, idempotencyKey);
      await paymentRef.set({
        saspayPaymentId: result.id || null,
        checkoutUrl: result.checkout_url || "",
        instructions: result.instructions || "",
      }, { merge: true });
      return {
        paymentId: paymentRef.id,
        checkoutUrl: result.checkout_url || "",
        instructions: result.instructions || "",
        status: result.status || "PENDING",
      };
    }
    const checkout = {
      amount: toSaspayAmount(amount),
      currency: "XOF",
      country: "BF",
      description: `Go Depanne ${paymentRef.id}`,
      customer_email: user.email || `client+${uid}@godepanne.bf`,
      customer_name: user.name || "Client Go Depanne",
      metadata: { paymentId: paymentRef.id, type },
    };
    if (phone) checkout.customer_phone = phone;
    result = await saspayRequest(apiKey(), "POST", "/checkout-sessions/", checkout, idempotencyKey);
    await paymentRef.set({
      saspaySessionId: result.id || null,
      checkoutUrl: result.checkout_url || "",
    }, { merge: true });
    return {
      paymentId: paymentRef.id,
      checkoutUrl: result.checkout_url || "",
      status: result.status || "PENDING",
    };
  } catch (error) {
    await paymentRef.set({ status: "FAILED", error: error.message }, { merge: true });
    if (error instanceof HttpsError) throw error;
    if (error instanceof SasPayError && error.code === "prepayment_otp_missing") {
      throw new HttpsError("failed-precondition", "Ce réseau demande un code OTP avant le paiement.");
    }
    throw new HttpsError("internal", error.message || "Paiement impossible.");
  }
});

exports.verifyPayment = onCall(callableSecrets, async (request) => {
  const uid = requireAuth(request);
  const paymentId = request.data?.paymentId;
  if (!paymentId) throw new HttpsError("invalid-argument", "Paiement manquant.");
  const snap = await db.collection("payments").doc(paymentId).get();
  if (!snap.exists) throw new HttpsError("not-found", "Paiement introuvable.");
  const payment = snap.data();
  if (payment.uid !== uid && !(await isAdmin(uid))) {
    throw new HttpsError("permission-denied", "Ce paiement ne vous appartient pas.");
  }
  const verified = await verifyStoredPayment(payment);
  const success = paidEnough(verified, payment.amount);
  if (success) {
    if (verified.id && !payment.saspayPaymentId) {
      await snap.ref.set({ saspayPaymentId: verified.id }, { merge: true });
    }
    await applySuccess(paymentId, verified);
  }
  return { paid: success, status: verified.status || verified.transaction_status || "PENDING" };
});

exports.saspayWebhook = onRequest({ secrets: [saspayKey, saspayWebhook], region: "europe-west1" }, async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).send("POST uniquement");
    return;
  }
  const raw = req.rawBody ? req.rawBody.toString("utf8") : JSON.stringify(req.body || {});
  const signature = req.get("X-Webhook-Signature");
  const timestamp = req.get("X-Webhook-Timestamp");
  const secret = saspayWebhook.value();
  if (!validSignature(raw, signature, timestamp, secret)) {
    res.status(401).send("signature invalide");
    return;
  }
  const event = req.body?.event;
  const data = req.body?.data || {};
  if (event !== "transaction.success" || !data.id) {
    res.status(200).json({ ok: true, ignored: true });
    return;
  }
  const found = await db.collection("payments").where("saspayPaymentId", "==", data.id).limit(1).get();
  if (found.empty) {
    res.status(200).json({ ok: true, pendingMatch: true });
    return;
  }
  const payment = found.docs[0];
  try {
    const verified = await saspayRequest(apiKey(), "GET", `/payments/${data.id}/verify/`);
    if (paidEnough(verified, payment.get("amount"))) {
      await applySuccess(payment.id, verified);
    }
  } catch (error) {
    console.error("webhook verify", error.message);
    res.status(500).send("verification en echec");
    return;
  }
  res.status(200).json({ ok: true });
});

exports.reconcilePayments = onSchedule({
  schedule: "every 5 minutes",
  secrets: [saspayKey],
  region: "europe-west1",
}, async () => {
  const since = admin.firestore.Timestamp.fromMillis(Date.now() - 6 * 60 * 60 * 1000);
  const pending = await db.collection("payments")
    .where("status", "==", "PENDING")
    .where("createdAt", ">=", since)
    .limit(20)
    .get();
  for (const doc of pending.docs) {
    try {
      const verified = await verifyStoredPayment(doc.data());
      if (paidEnough(verified, doc.get("amount"))) await applySuccess(doc.id, verified);
    } catch (error) {
      console.error("reconcile", doc.id, error.message);
    }
  }
});

exports.respondToMission = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  const user = await assertNotBlocked(uid);
  if (user.role !== "technician") throw new HttpsError("permission-denied", "Réservé aux dépanneurs.");
  const techSnap = await db.collection("technicians").doc(uid).get();
  if (!techSnap.exists || techSnap.get("verified") !== true) {
    throw new HttpsError("failed-precondition", "Votre dossier doit être validé avant d’accepter une mission.");
  }
  const tech = techSnap.data();
  const config = await settings();
  if (Number(tech.commissionDue || 0) > config.debtLimit) {
    throw new HttpsError("failed-precondition", "Réglez d’abord la commission due.");
  }
  const missionRef = db.collection("missions").doc(request.data?.missionId || "");
  const missionSnap = await missionRef.get();
  if (!missionSnap.exists) throw new HttpsError("not-found", "Mission introuvable.");
  const mission = missionSnap.data();
  if (mission.status !== "pending") throw new HttpsError("failed-precondition", "Cette demande n’est plus disponible.");
  if (mission.technicianId && mission.technicianId !== uid) {
    throw new HttpsError("permission-denied", "Cette demande est adressée à un autre dépanneur.");
  }
  if (!request.data?.accept) {
    if (mission.technicianId === uid) {
      await missionRef.update({
        status: "refused",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    return { ok: true, status: "refused" };
  }
  const loc = mission.location;
  const base = tech.baseLocation;
  if (!mission.technicianId && loc && base) {
    const km = distanceKm(base.latitude, base.longitude, loc.latitude, loc.longitude);
    if (km > Number(tech.zoneRadiusKm || 15)) {
      throw new HttpsError("failed-precondition", "Cette demande est hors de votre zone.");
    }
  }
  const price = Math.max(100, Number(request.data?.agreedPrice || mission.indicativePrice || 0));
  const client = await loadUser(mission.clientId);
  await missionRef.update({
    status: "accepted",
    technicianId: uid,
    technicianName: tech.name || user.name,
    technicianPhone: user.phone || null,
    clientPhone: client.phone || null,
    agreedPrice: price,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await missionRef.collection("messages").add({
    senderId: "system",
    type: "system",
    text: `${tech.name || "Le dépanneur"} a accepté. Prix confirmé : ${price} F CFA.`,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await notify(client.fcmToken, "Demande acceptée", `${tech.name || "Un dépanneur"} arrive pour vous.`, missionRef.id);
  return { ok: true, status: "accepted" };
});

exports.updateMissionStatus = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  const user = await assertNotBlocked(uid);
  const status = request.data?.status;
  const missionRef = db.collection("missions").doc(request.data?.missionId || "");
  const snap = await missionRef.get();
  if (!snap.exists) throw new HttpsError("not-found", "Mission introuvable.");
  const mission = snap.data();
  const adminUser = user.role === "admin";
  const allowed = {
    accepted: ["en_route"],
    en_route: ["in_progress"],
    in_progress: ["completed"],
    pending: ["cancelled"],
    accepted_cancel: ["cancelled"],
  };
  if (status === "cancelled") {
    if (!adminUser && mission.clientId !== uid) {
      throw new HttpsError("permission-denied", "Seul le client peut annuler.");
    }
    if (!["pending", "accepted"].includes(mission.status) && !adminUser) {
      throw new HttpsError("failed-precondition", "Cette demande ne peut plus être annulée.");
    }
  } else if (!adminUser) {
    if (mission.technicianId !== uid) throw new HttpsError("permission-denied", "Mission non assignée.");
    const next = allowed[mission.status] || [];
    if (!next.includes(status)) throw new HttpsError("failed-precondition", "Changement de statut impossible.");
  }
  const config = await settings();
  const price = Number(mission.agreedPrice || mission.indicativePrice || 0);
  const tech = mission.technicianId
    ? (await db.collection("technicians").doc(mission.technicianId).get()).data() || {}
    : {};
  const rate = tech.premiumUntil && tech.premiumUntil.toDate() > new Date()
    ? config.premiumCommissionRate
    : config.commissionRate;
  await missionRef.update({
    status,
    cancelReason: request.data?.reason || null,
    commissionAmount: status === "completed" ? commissionOf(price, rate) : mission.commissionAmount || 0,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  if (status === "completed") {
    const client = await loadUser(mission.clientId);
    await notify(client.fcmToken, "Intervention terminée", "Vous pouvez payer et laisser un avis.", missionRef.id);
  }
  return { ok: true };
});

exports.declareCashPayment = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  await assertNotBlocked(uid);
  const missionRef = db.collection("missions").doc(request.data?.missionId || "");
  const snap = await missionRef.get();
  if (!snap.exists) throw new HttpsError("not-found", "Mission introuvable.");
  const mission = snap.data();
  if (mission.clientId !== uid && mission.technicianId !== uid) {
    throw new HttpsError("permission-denied", "Cette mission ne vous concerne pas.");
  }
  if (mission.status !== "completed") {
    throw new HttpsError("failed-precondition", "Terminez d’abord l’intervention.");
  }
  if (mission.paymentStatus === "paid" || mission.paymentStatus === "cash") {
    throw new HttpsError("already-exists", "Le paiement est déjà enregistré.");
  }
  const config = await settings();
  const price = Number(mission.agreedPrice || mission.indicativePrice || 0);
  const techSnap = mission.technicianId
    ? await db.collection("technicians").doc(mission.technicianId).get()
    : null;
  const tech = techSnap?.data() || {};
  const rate = tech.premiumUntil && tech.premiumUntil.toDate() > new Date()
    ? config.premiumCommissionRate
    : config.commissionRate;
  const commission = commissionOf(price, rate);
  await missionRef.update({
    paymentStatus: "cash",
    paymentMethod: "cash",
    commissionAmount: commission,
    commissionPaid: false,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  if (mission.technicianId) {
    await db.collection("technicians").doc(mission.technicianId).set({
      totalEarnings: admin.firestore.FieldValue.increment(price),
      commissionDue: admin.firestore.FieldValue.increment(commission),
    }, { merge: true });
  }
  return { ok: true, commission };
});

exports.rateMission = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  const rating = Number(request.data?.rating);
  if (rating < 1 || rating > 5) throw new HttpsError("invalid-argument", "Note entre 1 et 5.");
  const missionRef = db.collection("missions").doc(request.data?.missionId || "");
  await db.runTransaction(async (tx) => {
    const missionSnap = await tx.get(missionRef);
    if (!missionSnap.exists) throw new HttpsError("not-found", "Mission introuvable.");
    const mission = missionSnap.data();
    if (mission.clientId !== uid) throw new HttpsError("permission-denied", "Seul le client note.");
    if (mission.status !== "completed") throw new HttpsError("failed-precondition", "Mission non terminée.");
    if (mission.rating) throw new HttpsError("already-exists", "Avis déjà publié.");
    const techRef = db.collection("technicians").doc(mission.technicianId);
    const techSnap = await tx.get(techRef);
    const count = Number(techSnap.get("reviewCount") || 0);
    const current = Number(techSnap.get("rating") || 0);
    const next = ((current * count) + rating) / (count + 1);
    tx.update(missionRef, {
      rating,
      review: String(request.data?.review || "").slice(0, 500),
      ratedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(techRef, {
      rating: Math.round(next * 10) / 10,
      reviewCount: count + 1,
    }, { merge: true });
  });
  return { ok: true };
});

exports.validateTechnician = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  await requireAdmin(uid);
  const target = request.data?.uid;
  if (!target) throw new HttpsError("invalid-argument", "Dépanneur manquant.");
  const approved = request.data?.approved === true;
  await db.collection("technicians").doc(target).set({
    verified: approved,
    verificationStatus: approved ? "approved" : "rejected",
    rejectionNote: approved ? null : String(request.data?.note || ""),
    reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  const user = await db.collection("users").doc(target).get();
  await notify(
    user.get("fcmToken"),
    approved ? "Dossier validé" : "Dossier à corriger",
    approved ? "Vous pouvez activer votre disponibilité." : "Ouvrez l’application pour le motif.",
    "",
  );
  return { ok: true };
});

exports.setUserBlocked = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  await requireAdmin(uid);
  const target = request.data?.uid;
  if (!target || target === uid) throw new HttpsError("invalid-argument", "Compte invalide.");
  await db.collection("users").doc(target).set({
    blocked: request.data?.blocked === true,
    blockedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  return { ok: true };
});

exports.deleteMyAccount = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  await db.collection("users").doc(uid).set({
    name: "Compte supprimé",
    email: null,
    phone: null,
    photoUrl: null,
    fcmToken: null,
    blocked: true,
    deletedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  await db.collection("technicians").doc(uid).set({
    name: "Compte supprimé",
    bio: "",
    photoUrl: null,
    available: false,
    payoutPhone: null,
    idDocumentPath: null,
  }, { merge: true });
  await admin.auth().deleteUser(uid);
  return { ok: true };
});

exports.claimAdmin = onCall({ region: "europe-west1" }, async (request) => {
  const uid = requireAuth(request);
  const email = (request.auth.token.email || "").toLowerCase();
  const allowed = adminEmails.value().split(",").map((item) => item.trim().toLowerCase()).filter(Boolean);
  if (!email || !allowed.includes(email)) {
    throw new HttpsError("permission-denied", "Cet e-mail n’est pas autorisé à devenir administrateur.");
  }
  await db.collection("users").doc(uid).set({ role: "admin" }, { merge: true });
  return { ok: true };
});

exports.onMissionCreated = onDocumentCreated({
  document: "missions/{missionId}",
  region: "europe-west1",
}, async (event) => {
  const mission = event.data?.data();
  if (!mission) return;
  await db.collection("stats").doc("global").set({
    missionsCount: admin.firestore.FieldValue.increment(1),
  }, { merge: true });
  const techs = await db.collection("technicians")
    .where("verified", "==", true)
    .where("available", "==", true)
    .limit(40)
    .get();
  const loc = mission.location;
  for (const doc of techs.docs) {
    if (mission.technicianId && doc.id !== mission.technicianId) continue;
    const tech = doc.data();
    if (!(tech.services || []).includes(mission.serviceType)) continue;
    if (!mission.technicianId && loc && tech.baseLocation) {
      const km = distanceKm(tech.baseLocation.latitude, tech.baseLocation.longitude, loc.latitude, loc.longitude);
      if (km > Number(tech.zoneRadiusKm || 15)) continue;
    }
    const user = await db.collection("users").doc(doc.id).get();
    await notify(user.get("fcmToken"), "Nouvelle demande", mission.description || "Une intervention vous attend.", event.params.missionId);
  }
});

exports.onUserCreated = onDocumentCreated({
  document: "users/{uid}",
  region: "europe-west1",
}, async () => {
  await db.collection("stats").doc("global").set({
    usersCount: admin.firestore.FieldValue.increment(1),
  }, { merge: true });
});

function validSignature(rawBody, signature, timestamp, secret) {
  if (!signature || !timestamp || !secret) return false;
  const ts = Number(timestamp);
  if (!Number.isFinite(ts) || Math.abs(Math.floor(Date.now() / 1000) - ts) > 300) return false;
  const expected = crypto.createHmac("sha256", secret).update(`${timestamp}.${rawBody}`).digest("hex");
  const left = Buffer.from(String(signature));
  const right = Buffer.from(expected);
  return left.length === right.length && crypto.timingSafeEqual(left, right);
}

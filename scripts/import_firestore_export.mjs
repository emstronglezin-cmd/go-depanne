/**
 * Import contrôlé d'un export Firestore JSON vers Supabase.
 * Aucune donnée Firebase n'a été migrée : le projet n'avait pas de clés réelles.
 *
 * Usage, après export des collections users, technicians, missions, messages :
 *   SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node scripts/import_firestore_export.mjs export.json
 *
 * La clé service_role reste dans l'environnement du poste, jamais dans Git.
 * Le script n'efface pas la source. Relancez-le seulement après avoir vérifié un essai.
 */
import { readFile } from "node:fs/promises";

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const file = process.argv[2];
if (!url || !key || !file) {
  console.error("SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY et un fichier JSON sont requis.");
  process.exit(1);
}

const raw = JSON.parse(await readFile(file, "utf8"));
const users = raw.users || raw.profiles || [];
const technicians = raw.technicians || [];
const missions = raw.missions || [];
const messages = raw.messages || [];

async function upsert(table, rows) {
  if (!rows.length) return;
  const response = await fetch(`${url}/rest/v1/${table}`, {
    method: "POST",
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
      Prefer: "resolution=merge-duplicates",
    },
    body: JSON.stringify(rows),
  });
  if (!response.ok) {
    throw new Error(`${table} ${response.status} ${await response.text()}`);
  }
  console.log(`${table}: ${rows.length}`);
}

await upsert("profiles", users.map((row) => ({
  id: row.id,
  name: row.name,
  role: row.role,
  email: row.email ?? null,
  phone: row.phone ?? null,
  photo_url: row.photoUrl ?? row.photo_url ?? null,
  city: row.city ?? "Ouagadougou",
  blocked: row.blocked === true,
})));
await upsert("technicians", technicians.map((row) => ({
  id: row.id,
  name: row.name,
  services: row.services ?? ["autres"],
  bio: row.bio ?? "",
  city: row.city ?? "Ouagadougou",
  indicative_price: row.indicativePrice ?? row.indicative_price ?? 5000,
  available: row.available === true,
  verified: row.verified === true,
  verification_status: row.verificationStatus ?? row.verification_status ?? "pending",
  lat: row.lat ?? row.location?.latitude ?? null,
  lng: row.lng ?? row.location?.longitude ?? null,
})));
await upsert("missions", missions.map((row) => ({
  id: row.id,
  client_id: row.clientId ?? row.client_id,
  client_name: row.clientName ?? row.client_name,
  technician_id: row.technicianId ?? row.technician_id ?? null,
  service_type: row.serviceType ?? row.service_type,
  description: row.description,
  address: row.address ?? "",
  city: row.city ?? "Ouagadougou",
  lat: row.lat ?? row.location?.latitude,
  lng: row.lng ?? row.location?.longitude,
  indicative_price: row.indicativePrice ?? row.indicative_price,
  status: row.status ?? "pending",
})));
await upsert("messages", messages.map((row) => ({
  id: row.id,
  mission_id: row.missionId ?? row.mission_id,
  sender_id: row.senderId ?? row.sender_id,
  body: row.text ?? row.body,
  type: row.type ?? "text",
})));
console.log("Import terminé. Vérifiez les comptes dans le tableau Supabase avant d'effacer l'export source.");

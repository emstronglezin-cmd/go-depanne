import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};
const BF_COUNTRY_ID = "7f470804-76cf-4c28-b845-6bc12932929b";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    await requireUser(req);
    const key = Deno.env.get("SASPAY_API_KEY");
    if (!key) return fail(412, "Clé SasPay absente du serveur.");
    try {
      const rates = await saspay(key, "/pricing/my-rates/");
      const rows = Array.isArray(rates) ? rates : rates.results || [];
      const networks = rows
        .filter((row) => row.country_code === "BF" && row.payin && row.payin.available)
        .map((row) => ({
          code: row.network_code,
          name: row.network_name,
          otpRequired: row.payin.otp_required === true,
          otpInstructions: row.payin.otp_instructions || "",
        }));
      if (networks.length) return ok({ networks });
    } catch (_error) {
      // Le repli documenté est la liste des réseaux du pays.
    }
    const listed = await saspay(key, "/networks/?page=1&page_size=100");
    const results = listed.results || [];
    return ok({
      networks: results
        .filter((row) => row.country === BF_COUNTRY_ID && row.is_active !== false)
        .map((row) => ({
          code: row.code,
          name: row.name,
          otpRequired: false,
          otpInstructions: "",
        })),
    });
  } catch (error) {
    return fail(error.status || 500, error.message || "Réseaux indisponibles.");
  }
});

function ok(body) {
  return new Response(JSON.stringify(body), { status: 200, headers: cors });
}
function fail(status, message) {
  return new Response(JSON.stringify({ message }), { status, headers: cors });
}
async function requireUser(req) {
  const header = req.headers.get("Authorization") || "";
  const client = createClient(Deno.env.get("SUPABASE_URL"), Deno.env.get("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: header } },
  });
  const { data, error } = await client.auth.getUser();
  if (error || !data.user) {
    const err = new Error("Connectez-vous pour continuer.");
    err.status = 401;
    throw err;
  }
  return data.user;
}
async function saspay(apiKey, path) {
  const base = Deno.env.get("SASPAY_BASE_URL") || "https://api.saspay.me/api/v1";
  const response = await fetch(`${base}${path}`, {
    headers: { Authorization: `Bearer ${apiKey}`, Accept: "application/json" },
  });
  const text = await response.text();
  let json = {};
  try { json = text ? JSON.parse(text) : {}; } catch { json = { message: text }; }
  const data = json && json.data && json.success !== false ? json.data : (json || {});
  if (!response.ok || json.success === false) {
    const error = new Error("SasPay a refusé la liste des réseaux.");
    error.status = response.status;
    throw error;
  }
  return data;
}

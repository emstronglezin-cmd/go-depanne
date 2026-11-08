const BASE = "https://api.saspay.me/api/v1";

class SasPayError extends Error {
  constructor(message, code, status) {
    super(message);
    this.name = "SasPayError";
    this.code = code || "saspay_error";
    this.status = status || 400;
  }
}

function unwrap(json) {
  if (json && typeof json === "object" && json.data && json.success !== false) {
    return json.data;
  }
  return json || {};
}

async function saspayRequest(apiKey, method, path, body, idempotencyKey) {
  const headers = {
    Authorization: `Bearer ${apiKey}`,
    Accept: "application/json",
  };
  if (body) headers["Content-Type"] = "application/json";
  if (idempotencyKey) headers["Idempotency-Key"] = idempotencyKey;
  const response = await fetch(`${BASE}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await response.text();
  let json = {};
  try {
    json = text ? JSON.parse(text) : {};
  } catch {
    json = { message: text };
  }
  const data = unwrap(json);
  if (!response.ok || json.success === false) {
    const err = json.error || data || json;
    const message = err.detail || err.message || json.message || "SasPay a refusé l'opération.";
    const code = err.code || json.code || "saspay_error";
    throw new SasPayError(
      typeof message === "string" ? message : "SasPay a refusé l'opération.",
      String(code),
      response.status,
    );
  }
  return data;
}

module.exports = { saspayRequest, SasPayError };

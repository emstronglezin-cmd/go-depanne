function commissionOf(amount, rate) {
  const value = Number(amount);
  const ratio = Number(rate);
  if (!Number.isFinite(value) || !Number.isFinite(ratio) || value <= 0 || ratio <= 0) {
    return 0;
  }
  return Math.round(value * ratio);
}

function technicianNet(amount, rate) {
  return Math.max(0, Math.round(Number(amount)) - commissionOf(amount, rate));
}

function toSaspayAmount(amount) {
  const value = Math.round(Number(amount));
  if (!Number.isFinite(value) || value < 100) {
    throw new Error("Montant trop faible pour SasPay.");
  }
  return `${value}.00`;
}

function parseAmount(raw) {
  const value = Number(raw);
  return Number.isFinite(value) ? Math.round(value) : 0;
}

module.exports = { commissionOf, technicianNet, toSaspayAmount, parseAmount };

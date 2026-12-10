import 'app_config.dart';

/// Commission arrondie au franc CFA. Même formule que SQL commission_of et Edge Functions.
int commissionOf(int amount, double rate) {
  if (amount <= 0 || rate <= 0) return 0;
  return (amount * rate).round();
}

int technicianNet(int amount, double rate) {
  final net = amount - commissionOf(amount, rate);
  return net < 0 ? 0 : net;
}

String formatFcfa(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('\u202f');
    buffer.write(digits[i]);
  }
  return '${negative ? '-' : ''}$buffer\u00a0F\u00a0CFA';
}

String formatRate(double rate) {
  final pct = rate * 100;
  final rounded = pct.roundToDouble();
  if ((pct - rounded).abs() < 0.05) {
    return '${rounded.toInt()} %';
  }
  return '${pct.toStringAsFixed(1).replaceAll('.', ',')} %';
}

String saspayAmount(int amount) {
  if (amount < AppConfig.minPayment) {
    throw ArgumentError('Montant inférieur au minimum SasPay.');
  }
  return '$amount.00';
}

/// Un montant peut-il être payé via SasPay ? (minimum prestataire : 100 F CFA)
bool isPayableAmount(int amount) => amount >= AppConfig.minPayment;

/// Plafonne un règlement de commission au solde réellement dû.
int clampSettlement(int requested, int due) {
  if (due <= 0) return 0;
  if (requested <= 0) return due;
  return requested > due ? due : requested;
}

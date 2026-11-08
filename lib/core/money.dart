import 'app_config.dart';

/// Commission arrondie au franc CFA. Même formule que functions/money.js.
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

String formatRate(double rate) => '${(rate * 100).round()} %';

String saspayAmount(int amount) {
  if (amount < AppConfig.minPayment) {
    throw ArgumentError('Montant inférieur au minimum SasPay.');
  }
  return '$amount.00';
}

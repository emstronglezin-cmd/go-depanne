import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_config.dart';
import 'package:go_depanne/core/money.dart';

void main() {
  test('commissions 5 % standard et 3 % Premium alignées avec le serveur', () {
    expect(AppConfig.commissionRate, 0.05);
    expect(AppConfig.premiumCommissionRate, 0.03);
    expect(commissionOf(10000, 0.05), 500);
    expect(technicianNet(10000, 0.05), 9500);
    expect(commissionOf(10000, 0.03), 300);
    expect(technicianNet(10000, 0.03), 9700);
    expect(commissionOf(0, 0.05), 0);
    expect(formatRate(0.05), '5 %');
    expect(formatRate(0.03), '3 %');
    expect(formatRate(0.025), '2,5 %');
    expect(formatFcfa(12500).contains('12'), isTrue);
    expect(formatFcfa(12500).contains('500'), isTrue);
    expect(formatFcfa(12500).contains('CFA'), isTrue);
    expect(saspayAmount(2500), '2500.00');
  });
}

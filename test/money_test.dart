import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/money.dart';

void main() {
  test('la commission de 10 % suit le même arrondi que le serveur', () {
    expect(commissionOf(10000, 0.10), 1000);
    expect(technicianNet(10000, 0.10), 9000);
    expect(commissionOf(0, 0.10), 0);
    expect(formatFcfa(12500).contains('12'), isTrue);
    expect(formatFcfa(12500).contains('500'), isTrue);
    expect(formatFcfa(12500).contains('CFA'), isTrue);
    expect(saspayAmount(2500), '2500.00');
  });
}

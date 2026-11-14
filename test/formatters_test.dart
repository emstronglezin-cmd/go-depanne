import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/formatters.dart';

void main() {
  test('un numéro burkinabè est normalisé', () {
    expect(normalizeBfPhone('70 12 34 56'), '+22670123456');
    expect(isBfPhone('70123456'), isTrue);
    expect(isBfPhone('123'), isFalse);
    expect(initialsOf('Awa Traore'), 'AT');
  });
}

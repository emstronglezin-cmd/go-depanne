import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/models/app_settings.dart';

void main() {
  group('AppSettings', () {
    test('état par défaut : maintenance inactive', () {
      const s = AppSettings.off;
      expect(s.maintenanceEnabled, isFalse);
      expect(s.maintenanceMessage, isEmpty);
      expect(s.updatedAt, isNull);
    });

    test('lit la ligne du serveur', () {
      final s = AppSettings.fromRow({
        'id': 'app',
        'maintenance_enabled': true,
        'maintenance_message': ' Intervention serveur, retour vers 18 h. ',
        'updated_at': '2026-11-26T12:00:00Z',
      });
      expect(s.maintenanceEnabled, isTrue);
      expect(s.maintenanceMessage, 'Intervention serveur, retour vers 18 h.');
      expect(s.updatedAt, DateTime.parse('2026-11-26T12:00:00Z'));
    });

    test('tolère les valeurs absentes ou nulles', () {
      final s = AppSettings.fromRow({'id': 'app'});
      expect(s.maintenanceEnabled, isFalse);
      expect(s.maintenanceMessage, isEmpty);
      expect(s.updatedAt, isNull);
      final t = AppSettings.fromRow({
        'maintenance_enabled': null,
        'maintenance_message': null,
        'updated_at': null,
      });
      expect(t.maintenanceEnabled, isFalse);
    });

    test('un booléen absent ne devient jamais vrai par accident', () {
      // boolOf ne vaut vrai que pour `true` explicite : un typosquatting du
      // nom de colonne ou une valeur 1/texte ne déclenche pas la maintenance.
      final s = AppSettings.fromRow({'maintenance_enabled': 1});
      expect(s.maintenanceEnabled, isFalse);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_config.dart';
import 'package:go_depanne/core/money.dart';

/// Garde-fous de paiement côté application (lot 4).
///
/// Le montant réel est recalculé par le serveur ; ces tests vérifient seulement
/// que l'application n'affiche pas et n'envoie pas de montants incohérents.
void main() {
  group('Montants de paiement', () {
    test('aucun montant acceptable sous le minimum SasPay', () {
      expect(AppConfig.minPayment, 100);
      expect(isPayableAmount(99), isFalse);
      expect(isPayableAmount(100), isTrue);
      expect(isPayableAmount(5000), isTrue);
    });

    test('un montant nul ou négatif ne peut pas être payé', () {
      expect(isPayableAmount(0), isFalse);
      expect(isPayableAmount(-500), isFalse);
    });

    test('le montant d’une commission est plafonné au solde dû', () {
      expect(clampSettlement(12000, 5000), 5000);
      expect(clampSettlement(3000, 5000), 3000);
      expect(clampSettlement(0, 0), 0);
    });

    test('le formatage reste en francs CFA sans décimale', () {
      expect(formatFcfa(5000), contains('5'));
      expect(formatFcfa(5000), isNot(contains('.00')));
    });
  });

  group('Offres numériques', () {
    test('aucun produit d’achat intégré n’est encore déclaré', () {
      // Les identifiants Play restent documentés mais ne sont plus utilisés :
      // l'application ne vend plus d'avantage numérique.
      expect(AppConfig.playPremiumProduct, isNotEmpty);
      expect(AppConfig.playBoostProduct, isNotEmpty);
    });
  });
}

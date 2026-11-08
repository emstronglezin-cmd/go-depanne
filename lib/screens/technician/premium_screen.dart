import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../services/admin_service.dart';
import '../../services/functions_client.dart';
import '../../widgets/ui.dart';

class PremiumScreen extends StatelessWidget {
  const PremiumScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Visibilité')),
      body: StreamBuilder(
        stream: context.read<AdminService>().watchSettings(),
        builder: (context, snap) {
          final settings = snap.data;
          final allowSaspay = settings?.allowInAppDigitalSaspay == true;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Être vu en premier.',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Le premium baisse la commission et la mise en avant place votre profil en tête de liste. Ce sont des avantages numériques : sur le Play Store, ils passent par Google Play, pas par un lien de paiement externe.',
                style: TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              _Offer(
                title: 'Premium 30 jours',
                price: formatFcfa(
                    settings?.premiumPrice ?? AppConfig.premiumPrice),
                points: const [
                  'Commission réduite',
                  'Badge premium',
                  'Priorité sur les demandes ouvertes',
                ],
                onBuy: () => _buy(context, AppConfig.playPremiumProduct,
                    'subscription', allowSaspay),
              ),
              const SizedBox(height: 12),
              _Offer(
                title: 'Mise en avant 7 jours',
                price: formatFcfa(settings?.boostPrice ?? AppConfig.boostPrice),
                points: const [
                  'Profil épinglé sur l’accueil',
                  'Repère doré sur la carte',
                ],
                onBuy: () => _buy(
                    context, AppConfig.playBoostProduct, 'boost', allowSaspay),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _buy(
    BuildContext context,
    String productId,
    String type,
    bool allowSaspay,
  ) async {
    if (allowSaspay) {
      try {
        final data =
            await context.read<FunctionsClient>().call('createPayment', {
          'type': type,
          'method': 'checkout',
        });
        final url = data['checkoutUrl'] as String? ?? '';
        if (context.mounted) {
          showAppSnack(
            context,
            url.isEmpty
                ? 'Demande créée. Vérifiez ensuite le statut dans Revenus.'
                : 'Ouvrez le paiement SasPay puis revenez dans l’application.',
          );
        }
        return;
      } catch (e) {
        if (context.mounted) showAppSnack(context, '$e', error: true);
        return;
      }
    }
    final iap = InAppPurchase.instance;
    final available = await iap.isAvailable();
    if (!available) {
      if (context.mounted) {
        showAppSnack(
          context,
          'Google Play n’est pas disponible. L’équipe peut activer le pack manuellement après un accord hors application.',
          error: true,
        );
      }
      return;
    }
    final response = await iap.queryProductDetails({productId});
    if (response.productDetails.isEmpty) {
      if (context.mounted) {
        showAppSnack(
          context,
          'Produit $productId absent de la console Play. Créez-le avant de vendre ce pack.',
          error: true,
        );
      }
      return;
    }
    await iap.buyNonConsumable(
      purchaseParam:
          PurchaseParam(productDetails: response.productDetails.first),
    );
  }
}

class _Offer extends StatelessWidget {
  const _Offer({
    required this.title,
    required this.price,
    required this.points,
    required this.onBuy,
  });

  final String title;
  final String price;
  final List<String> points;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    return GdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 4),
          Text(price,
              style: const TextStyle(
                  color: AppColors.forest, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final point in points)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.check_rounded,
                      size: 18, color: AppColors.forest),
                  const SizedBox(width: 6),
                  Expanded(child: Text(point)),
                ],
              ),
            ),
          const SizedBox(height: 10),
          GdButton(label: 'Activer', onPressed: onBuy),
        ],
      ),
    );
  }
}

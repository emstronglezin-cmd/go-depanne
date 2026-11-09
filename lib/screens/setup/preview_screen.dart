import 'package:flutter/material.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import 'payment_guide_screen.dart';

/// Aperçu sans Firebase, pour qu’un APK non configuré reste ouvrable.
class PreviewScreen extends StatelessWidget {
  const PreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.forestDeep,
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aperçu', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                  SizedBox(height: 4),
                  Text(
                    'Qui doit passer ?',
                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Les comptes, la carte et l’encaissement s’activent après Firebase et SasPay.',
                    style: TextStyle(color: Colors.white70, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionTitle('Métiers'),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.15,
              children: [
                for (final service in serviceCatalog)
                  ServiceTile(
                    service: service,
                    onTap: () => showAppSnack(
                      context,
                      'Branchez Firebase pour envoyer une vraie demande.',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            GdButton(
              label: 'Comment encaisser avec SasPay',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PaymentGuideScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

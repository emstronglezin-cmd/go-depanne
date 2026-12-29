import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../shared/widgets/kit.dart';

/// Écran affiché aux clients et techniciens pendant le mode maintenance.
///
/// L'administration ne le voit jamais (contournement par rôle) et l'écran
/// disparaît dès que le mode est désactivé : le flux `app_settings` reconstruit
/// l'arborescence sans action de l'utilisateur.
class MaintenancePage extends StatelessWidget {
  const MaintenancePage({super.key, this.message = ''});

  /// Message libre saisi par l'administration (280 caractères maximum).
  final String message;

  @override
  Widget build(BuildContext context) {
    final detail = message.trim().isNotEmpty
        ? message.trim()
        : 'Go Dépanne est en maintenance. Nous revenons très vite, '
            'merci de votre patience.';
    return Scaffold(
      backgroundColor: AppColors.night,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.engineering_rounded,
                  size: 56, color: AppColors.warning),
              const SizedBox(height: 20),
              const Text(
                'Maintenance en cours',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 28),
              PrimaryButton(
                label: 'Se déconnecter',
                secondary: true,
                onPressed: () => context.read<AuthProvider>().signOut(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

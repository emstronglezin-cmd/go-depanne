import 'package:flutter/material.dart';

import '../../core/app_config.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import '../legal/legal_screen.dart';
import 'login_screen.dart';
import 'phone_screen.dart';
import 'register_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandMark(size: 76),
              const SizedBox(height: 28),
              const Text(
                'Le bon dépanneur,\nsans tourner en rond.',
                style: TextStyle(
                    fontSize: 34, height: 1.05, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Text(
                'Électricité, plomberie, mécanique, clim ou informatique. À Ouagadougou et dans les villes du Burkina, en quelques minutes.',
                style: TextStyle(
                    color: AppColors.muted, fontSize: 16, height: 1.45),
              ),
              const Spacer(),
              const GdCard(
                child: Row(
                  children: [
                    Icon(Icons.verified_user_outlined, color: AppColors.forest),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Les dépanneurs sont validés par l’équipe avant de recevoir des missions.',
                        style: TextStyle(height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              GdButton(
                label: 'Créer un compte',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                ),
              ),
              const SizedBox(height: 10),
              GdButton(
                label: 'J’ai déjà un compte',
                secondary: true,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PhoneScreen()),
                  ),
                  child: const Text('Continuer avec le téléphone'),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalScreen()),
                  ),
                  child: const Text(
                    'Confidentialité · ${AppConfig.supportEmail}',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

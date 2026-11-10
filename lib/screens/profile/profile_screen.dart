import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/firebase_gate.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../legal/legal_screen.dart';
import '../setup/setup_screen.dart';
import '../technician/documents_screen.dart';
import '../technician/zone_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Row(
            children: [
              AvatarView(url: user.photoUrl, name: user.name, radius: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w700)),
                    Text(
                        user.role == 'technician'
                            ? 'Dépanneur'
                            : user.role == 'admin'
                                ? 'Administration'
                                : 'Client',
                        style: const TextStyle(color: AppColors.muted)),
                    if ((user.phone ?? '').isNotEmpty)
                      Text(displayPhone(user.phone),
                          style: const TextStyle(color: AppColors.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GdCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user.city,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if ((user.email ?? '').isNotEmpty)
                  Text(user.email!,
                      style: const TextStyle(color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (user.isTechnician) ...[
            _Tile(
              icon: Icons.photo_camera_outlined,
              label: 'Photo de profil',
              onTap: () async {
                final storage = context.read<StorageService>();
                final auth = context.read<AuthService>();
                final technicians = context.read<TechnicianService>();
                final file = await storage.pickImage();
                if (file == null || !context.mounted) return;
                final url = await storage.uploadAvatar(user.id, file);
                await auth.updatePhoto(user.id, url);
                await technicians.setPhoto(user.id, url);
              },
            ),
            _Tile(
              icon: Icons.badge_outlined,
              label: 'Pièce d’identité',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const DocumentsScreen())),
            ),
            _Tile(
              icon: Icons.radar_rounded,
              label: 'Zone d’intervention',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ZoneScreen())),
            ),
            StreamBuilder(
              stream: context.read<TechnicianService>().watch(user.id),
              builder: (context, snap) {
                final tech = snap.data;
                if (tech == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Métiers : ${tech.services.map((id) => serviceById(id).label).join(', ')}',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 8),
          if (!FirebaseGate.ready)
            _Tile(
              icon: Icons.cloud_off_outlined,
              label: 'Brancher Firebase et SasPay',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SetupScreen(failure: FirebaseGate.failure),
                ),
              ),
            ),
          _Tile(
            icon: Icons.policy_outlined,
            label: 'Confidentialité et conditions',
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const LegalScreen())),
          ),
          _Tile(
            icon: Icons.logout_rounded,
            label: 'Se déconnecter',
            onTap: () => context.read<AuthProvider>().signOut(),
          ),
          _Tile(
            icon: Icons.delete_outline,
            label: 'Supprimer mon compte',
            danger: true,
            onTap: () => _delete(context),
          ),
          const SizedBox(height: 12),
          const Text(
            '${AppConfig.appName} · ${AppConfig.supportEmail}',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer le compte ?'),
        content: const Text(
          'Votre profil sera anonymisé. Les missions déjà payées restent dans la comptabilité, sans votre numéro.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final functions = context.read<FunctionsClient>();
    final auth = context.read<AuthProvider>();
    try {
      await functions.call('deleteMyAccount');
      await auth.signOut();
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: danger ? AppColors.danger : AppColors.forest),
      title: Text(label,
          style: TextStyle(
              color: danger ? AppColors.danger : AppColors.ink,
              fontWeight: FontWeight.w600)),
      onTap: onTap,
    );
  }
}

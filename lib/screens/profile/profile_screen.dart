import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/backend_gate.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../legal/legal_screen.dart';
import '../technician/documents_screen.dart';
import '../technician/zone_screen.dart';
import 'edit_profile_screen.dart';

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
              GestureDetector(
                onTap: () => _changePhoto(context, user.id, user.isTechnician),
                child: AvatarView(url: user.photoUrl, name: user.name, radius: 32),
              ),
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
          _Tile(
            icon: Icons.edit_outlined,
            label: 'Modifier le profil',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => EditProfileScreen(user: user)),
            ),
          ),
          _Tile(
            icon: Icons.photo_camera_outlined,
            label: 'Photo de profil',
            onTap: () => _changePhoto(context, user.id, user.isTechnician),
          ),
          if (user.isTechnician) ...[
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
          if (!BackendGate.ready)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Le serveur est momentanément injoignable. Vos actions seront reprises dès qu’il répond.',
                style: TextStyle(color: AppColors.muted, height: 1.35),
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
            onTap: () async {
            try {
              await context.read<AuthProvider>().signOut();
            } catch (e) {
              if (context.mounted) showAppSnack(context, '$e', error: true);
            }
          },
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

  Future<void> _changePhoto(BuildContext context, String uid, bool technician) async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (camera == null || !context.mounted) return;
    final storage = context.read<StorageService>();
    try {
      final file = await storage.pickImage(camera: camera);
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Utiliser cette photo ?'),
          content: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, height: 220, fit: BoxFit.cover),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmer')),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      var spinner = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator(color: AppColors.forest)),
      );
      try {
        final url = await storage.uploadAvatar(uid, file);
        if (!context.mounted) return;
        await context.read<AuthService>().updatePhoto(uid, url);
        if (technician && context.mounted) {
          await context.read<TechnicianService>().setPhoto(uid, url);
        }
        if (context.mounted) showAppSnack(context, 'Photo enregistrée.');
      } catch (e) {
        if (context.mounted) showAppSnack(context, '$e', error: true);
      } finally {
        if (spinner && context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          spinner = false;
        }
      }
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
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

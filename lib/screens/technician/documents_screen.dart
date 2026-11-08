import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  bool _loading = false;

  Future<void> _upload(bool camera) async {
    final uid = context.read<AuthProvider>().user?.id;
    if (uid == null) return;
    setState(() => _loading = true);
    final storage = context.read<StorageService>();
    final technicians = context.read<TechnicianService>();
    try {
      final file = await storage.pickImage(camera: camera);
      if (file == null) return;
      final path = await storage.uploadIdentity(uid, file);
      await technicians.saveIdentityPath(uid, path);
      if (mounted) {
        showAppSnack(context, 'Pièce envoyée. Validation sous 24 h ouvrées.');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Justificatif')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Une pièce, pour la confiance.',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'CNI, passeport ou carte professionnelle. La photo n’est visible que par vous et l’administration. Elle n’est jamais affichée aux clients.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          GdButton(
            label: 'Prendre une photo',
            icon: Icons.photo_camera_outlined,
            loading: _loading,
            onPressed: () => _upload(true),
          ),
          const SizedBox(height: 10),
          GdButton(
            label: 'Choisir dans la galerie',
            secondary: true,
            onPressed: _loading ? null : () => _upload(false),
          ),
        ],
      ),
    );
  }
}

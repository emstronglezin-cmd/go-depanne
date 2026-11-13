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
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Envoyer ce justificatif ?'),
          content: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, height: 220, fit: BoxFit.cover),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Envoyer')),
          ],
        ),
      );
      if (confirmed != true) return;
      final path = await storage.uploadIdentity(uid, file);
      await technicians.saveIdentityPath(uid, path);
      if (mounted) {
        showAppSnack(context, 'Pièce envoyée. Elle est en attente de vérification.');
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
          StreamBuilder(
            stream: context.read<TechnicianService>().watch(
                  context.read<AuthProvider>().user?.id ?? '',
                ),
            builder: (context, snap) {
              final tech = snap.data;
              final status = tech?.verificationStatus ?? 'pending';
              final label = switch (status) {
                'approved' => 'Validé. Vous pouvez accepter des missions.',
                'rejected' =>
                  'Refusé. ${tech?.rejectionNote ?? 'Envoyez une pièce plus lisible.'}',
                _ => tech?.idDocumentPath == null
                    ? 'Non soumis. Envoyez une pièce pour demander la vérification.'
                    : 'En attente de vérification. Vous ne pouvez pas vous valider vous-même.',
              };
              return GdCard(child: Text(label, style: const TextStyle(height: 1.4)));
            },
          ),
          const SizedBox(height: 16),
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

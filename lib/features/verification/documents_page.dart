import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';

class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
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
      if (mounted) showNotice(context, 'Pièce envoyée. Elle est en attente de vérification.');
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Vérification')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          StreamBuilder(
            stream: context.read<TechnicianService>().watch(uid),
            builder: (context, snap) {
              final tech = snap.data;
              final status = tech?.verificationStatus ?? 'pending';
              final label = switch (status) {
                'approved' => 'Validé. Vous pouvez accepter des missions.',
                'rejected' => 'Refusé. ${tech?.rejectionNote ?? 'Envoyez une pièce plus lisible.'}',
                _ => tech?.idDocumentPath == null
                    ? 'Non soumis. Envoyez une pièce pour demander la vérification.'
                    : 'En attente. Vous ne pouvez pas vous valider vous-même.',
              };
              final tone = status == 'approved'
                  ? 'good'
                  : status == 'rejected'
                      ? 'bad'
                      : 'warn';
              return SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StatusPill(label: status == 'approved' ? 'Validé' : status == 'rejected' ? 'Refusé' : 'En attente', tone: tone),
                    const SizedBox(height: 10),
                    Text(label, style: const TextStyle(height: 1.4)),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'Prendre une photo de la pièce',
            loading: _loading,
            icon: Icons.photo_camera_outlined,
            onPressed: () => _upload(true),
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'Choisir dans la galerie',
            secondary: true,
            onPressed: _loading ? null : () => _upload(false),
          ),
          const SizedBox(height: 16),
          const Text(
            'La pièce reste privée. Seuls vous et l’administration pouvez la consulter.',
            style: TextStyle(color: AppColors.muted, height: 1.35),
          ),
        ],
      ),
    );
  }
}

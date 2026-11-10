import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import '../../models/technician_profile.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';

class ValidationScreen extends StatelessWidget {
  const ValidationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dossiers')),
      body: StreamBuilder<List<TechnicianProfile>>(
        stream: context.read<TechnicianService>().watchPendingValidation(),
        builder: (context, snap) {
          final items = snap.data ?? const <TechnicianProfile>[];
          if (items.isEmpty) {
            return const EmptyView(
              title: 'File vide',
              body: 'Aucun dépanneur en attente de validation.',
              icon: Icons.verified_outlined,
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final tech = items[index];
              return GdCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tech.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(tech.city,
                        style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Text(tech.services
                        .map((id) => serviceById(id).label)
                        .join(' · ')),
                    if (tech.bio.isNotEmpty)
                      Text(tech.bio,
                          maxLines: 3, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: tech.idDocumentPath == null
                              ? null
                              : () => _openDoc(context, tech.idDocumentPath!),
                          child: const Text('Voir la pièce'),
                        ),
                        TextButton(
                          onPressed: () => _decide(context, tech.id, true),
                          child: const Text('Valider'),
                        ),
                        TextButton(
                          onPressed: () => _decide(context, tech.id, false),
                          child: const Text('Refuser'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openDoc(BuildContext context, String path) async {
    try {
      final url = await context.read<StorageService>().downloadUrl(path);
      if (!context.mounted) return;
      final image = url.startsWith('http')
          ? Image.network(url)
          : Image.file(File(url.replaceFirst('file://', '')));
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: InteractiveViewer(child: image),
        ),
      );
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
  }

  Future<void> _decide(BuildContext context, String uid, bool approved) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title:
            Text(approved ? 'Valider ce dépanneur ?' : 'Refuser ce dossier ?'),
        content: TextField(
            controller: note,
            decoration: const InputDecoration(labelText: 'Note interne')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<FunctionsClient>().call('validateTechnician', {
        'uid': uid,
        'approved': approved,
        'note': note.text.trim(),
      });
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
    note.dispose();
  }
}

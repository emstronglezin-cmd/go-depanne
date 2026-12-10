import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/formatters.dart';
import '../../models/financial_models.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';

class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  String _docType = 'cnib';
  bool _docTypeInitialized = false;
  bool _busy = false;
  String? _busySide;

  Future<void> _pickAndUpload({
    required TechnicianProfile tech,
    required String side,
    required bool camera,
  }) async {
    if (tech.isKycLocked || tech.verificationStatus == 'pending') {
      showNotice(
        context,
        'Votre dossier est verrouillé pendant ou après la vérification.',
        error: true,
      );
      return;
    }
    setState(() {
      _busy = true;
      _busySide = side;
    });
    final storage = context.read<StorageService>();
    final functions = context.read<FunctionsClient>();
    try {
      final file = await storage.pickImage(camera: camera);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(side == 'front'
              ? 'Enregistrer le recto ?'
              : 'Enregistrer le verso ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(bytes, height: 210, fit: BoxFit.cover),
              ),
              const SizedBox(height: 10),
              const Text(
                'Assurez-vous que la pièce soit nette, complète et lisible sans reflet.',
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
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
      if (confirmed != true) return;

      final previousPath =
          side == 'front' ? tech.idDocumentFrontPath : tech.idDocumentBackPath;
      final uploaded = await storage.uploadKycSide(
        uid: tech.id,
        side: side,
        file: file,
      );
      await functions.call('saveKycDraftSide', {
        'side': side,
        'path': uploaded.path,
        'docType': _docType,
        'mime': uploaded.mime,
        'size': uploaded.sizeBytes,
      });
      if (previousPath != null && previousPath != uploaded.path) {
        await storage.deleteKycObject(previousPath);
      }
      if (mounted) {
        showNotice(
          context,
          side == 'front' ? 'Recto enregistré.' : 'Verso enregistré.',
        );
      }
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busySide = null;
        });
      }
    }
  }

  Future<void> _chooseSource(TechnicianProfile tech, String side) async {
    final choice = await showModalBottomSheet<bool>(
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
    if (choice == null || !mounted) return;
    await _pickAndUpload(tech: tech, side: side, camera: choice);
  }

  Future<void> _clearSide(TechnicianProfile tech, String side) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
            side == 'front' ? 'Supprimer le recto ?' : 'Supprimer le verso ?'),
        content:
            const Text('Vous devrez envoyer une nouvelle photo pour ce côté.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Non')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _busySide = side;
    });
    final functions = context.read<FunctionsClient>();
    final storage = context.read<StorageService>();
    try {
      final path =
          side == 'front' ? tech.idDocumentFrontPath : tech.idDocumentBackPath;
      await functions.call('clearKycSide', {'side': side});
      if (path != null) await storage.deleteKycObject(path);
      if (mounted) showNotice(context, 'Pièce retirée.');
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busySide = null;
        });
      }
    }
  }

  Future<void> _submitDossier(TechnicianProfile tech) async {
    if (!tech.hasBothSides) {
      showNotice(
        context,
        'Ajoutez le recto et le verso de votre pièce avant de soumettre.',
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<FunctionsClient>().call('submitKycDossier', {
        'docType': _docType,
      });
      if (mounted) {
        showNotice(
          context,
          'Dossier soumis avec succès. Un administrateur va l’examiner.',
        );
      }
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id ?? '';
    final techService = context.read<TechnicianService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Vérification d’identité (KYC)')),
      body: StreamBuilder<TechnicianProfile?>(
        stream: techService.watch(uid),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const LoadingCenter();
          }
          final tech = snap.data;
          if (tech == null) {
            return const EmptyState(
              title: 'Profil introuvable',
              body: 'Reconnectez-vous pour charger votre dossier.',
            );
          }
          if (!_docTypeInitialized) {
            _docType = tech.kycDocumentType;
            _docTypeInitialized = true;
          }
          final locked =
              tech.isKycLocked || tech.verificationStatus == 'pending';
          final status = tech.verificationStatus;
          final subtitle = switch (status) {
            'approved' =>
              'Votre identité est validée. Vous pouvez passer disponible et recevoir des missions.',
            'under_review' =>
              'Un administrateur analyse actuellement vos documents recto et verso.',
            'pending' =>
              'Dossier complet transmis. En attente d’ouverture par l’administration.',
            'rejected' => tech.rejectionNote ??
                'Dossier refusé. Remplacez les photos et soumettez à nouveau.',
            'resubmission_required' => tech.rejectionNote ??
                'Merci de renvoyer des photos plus lisibles (recto et verso).',
            'incomplete' => !tech.hasBothSides
                ? 'Il manque un côté de votre pièce. Téléversez le recto et le verso puis soumettez.'
                : 'Les deux côtés sont prêts. Cliquez sur « Soumettre mon dossier » pour l’envoyer.',
            _ =>
              'Téléversez le recto et le verso de votre pièce d’identité officielle puis soumettez votre dossier.',
          };

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StatusPill(
                            label: kycStatusLabel(status),
                            tone: kycStatusTone(status)),
                        const Spacer(),
                        Text(
                          kycDocumentTypeLabel(tech.kycDocumentType),
                          style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(subtitle, style: const TextStyle(height: 1.45)),
                    if (tech.kycSubmittedAt != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Soumis : ${formatWhen(tech.kycSubmittedAt)}',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: kycDocumentTypes.any((e) => e.$1 == _docType)
                    ? _docType
                    : 'cnib',
                decoration: const InputDecoration(
                    labelText: 'Type de pièce officielle'),
                items: [
                  for (final item in kycDocumentTypes)
                    DropdownMenuItem(value: item.$1, child: Text(item.$2)),
                ],
                onChanged: locked
                    ? null
                    : (value) {
                        if (value != null) setState(() => _docType = value);
                      },
              ),
              const SizedBox(height: 14),
              _KycSideCard(
                title: '1. Recto (face avant)',
                subtitle: 'Photo complète montrant votre nom et votre photo.',
                path: tech.idDocumentFrontPath ?? tech.idDocumentPath,
                legacyOnly: tech.idDocumentFrontPath == null &&
                    tech.idDocumentPath != null,
                mime: tech.kycFrontMime,
                sizeBytes: tech.kycFrontSize,
                busy: _busy && _busySide == 'front',
                locked: locked,
                onPick: () => _chooseSource(tech, 'front'),
                onClear: tech.idDocumentFrontPath == null
                    ? null
                    : () => _clearSide(tech, 'front'),
              ),
              const SizedBox(height: 12),
              _KycSideCard(
                title: '2. Verso (face arrière)',
                subtitle:
                    'Face arrière de la même pièce (code-barres / mentions).',
                path: tech.idDocumentBackPath,
                legacyOnly: false,
                mime: tech.kycBackMime,
                sizeBytes: tech.kycBackSize,
                busy: _busy && _busySide == 'back',
                locked: locked,
                onPick: () => _chooseSource(tech, 'back'),
                onClear: tech.idDocumentBackPath == null
                    ? null
                    : () => _clearSide(tech, 'back'),
              ),
              const SizedBox(height: 18),
              if (tech.canSubmitKyc ||
                  (!tech.isKycLocked && status != 'pending'))
                PrimaryButton(
                  label:
                      status == 'rejected' || status == 'resubmission_required'
                          ? 'Resoumettre mon dossier complet'
                          : 'Soumettre mon dossier pour vérification',
                  icon: Icons.verified_user_outlined,
                  loading: _busy && _busySide == null,
                  onPressed: (!tech.hasBothSides || _busy || locked)
                      ? null
                      : () => _submitDossier(tech),
                ),
              const SizedBox(height: 12),
              const Text(
                'Sécurité : vos pièces sont stockées dans un coffre privé et ne sont visibles que par vous et l’administrateur en charge du contrôle.',
                style: TextStyle(
                    color: AppColors.muted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 18),
              StreamBuilder<List<KycReviewEntry>>(
                stream: techService.watchKycReviews(uid),
                builder: (context, revSnap) {
                  final reviews = revSnap.data ?? const <KycReviewEntry>[];
                  if (reviews.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Historique du dossier',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      for (final r in reviews)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SoftCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        r.actionLabel,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      formatWhen(r.createdAt),
                                      style: const TextStyle(
                                          color: AppColors.muted, fontSize: 12),
                                    ),
                                  ],
                                ),
                                if ((r.note ?? '').isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(r.note!,
                                      style: const TextStyle(
                                          color: AppColors.muted)),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _KycSideCard extends StatelessWidget {
  const _KycSideCard({
    required this.title,
    required this.subtitle,
    required this.path,
    required this.legacyOnly,
    required this.mime,
    required this.sizeBytes,
    required this.busy,
    required this.locked,
    required this.onPick,
    this.onClear,
  });

  final String title;
  final String subtitle;
  final String? path;
  final bool legacyOnly;
  final String? mime;
  final int? sizeBytes;
  final bool busy;
  final bool locked;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final hasFile = (path ?? '').isNotEmpty;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              StatusPill(
                label: hasFile
                    ? (legacyOnly ? 'Ancienne pièce' : 'Reçu')
                    : 'Manquant',
                tone: hasFile ? (legacyOnly ? 'warn' : 'good') : 'bad',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          if (hasFile) ...[
            const SizedBox(height: 10),
            FutureBuilder<String>(
              future: context.read<StorageService>().downloadUrl(path!),
              builder: (context, snap) {
                final url = snap.data;
                if (url == null || !url.startsWith('http')) {
                  return Container(
                    height: 110,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.ivory,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: const Text('Aperçu enregistré'),
                  );
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    url,
                    height: 150,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => Container(
                      height: 90,
                      alignment: Alignment.center,
                      color: AppColors.ivory,
                      child: const Text('Fichier enregistré'),
                    ),
                  ),
                );
              },
            ),
            if (sizeBytes != null && sizeBytes! > 0) ...[
              const SizedBox(height: 6),
              Text(
                '${(sizeBytes! / 1024).round()} Ko · ${mime ?? 'image'}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ],
          if (!locked) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: hasFile ? 'Remplacer' : 'Ajouter',
                    secondary: hasFile,
                    loading: busy,
                    icon: Icons.upload_file_outlined,
                    onPressed: busy ? null : onPick,
                  ),
                ),
                if (onClear != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: busy ? null : onClear,
                    tooltip: 'Supprimer ce côté',
                    icon: const Icon(Icons.delete_outline,
                        color: AppColors.danger),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

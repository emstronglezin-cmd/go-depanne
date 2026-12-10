import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide FunctionsClient;

import '../../app/theme/app_theme.dart';
import '../../core/backend_gate.dart';
import '../../core/local_backend_scope.dart';
import '../../core/supabase_config.dart';
import '../../core/pending_actions.dart';
import '../../shared/widgets/kit.dart';

/// Écran affiché quand le serveur est injoignable en production.
///
/// Aucune donnée locale n'est proposée : l'utilisateur peut réessayer, ou
/// consulter les actions non sensibles mises en attente (qui ne concernent ni
/// l'argent, ni l'identité, ni la session).
class BackendUnavailablePage extends StatefulWidget {
  const BackendUnavailablePage({
    super.key,
    required this.onRetry,
    this.detail,
  });

  final Future<void> Function() onRetry;
  final String? detail;

  @override
  State<BackendUnavailablePage> createState() => _BackendUnavailablePageState();
}

class _BackendUnavailablePageState extends State<BackendUnavailablePage> {
  bool _busy = false;
  String? _error;

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onRetry();
      if (!mounted) return;
      if (!BackendGate.ready) {
        setState(() => _error =
            'Le serveur ne répond toujours pas. Réessayez dans un instant.');
      }
    } catch (e) {
      if (mounted)
        setState(() =>
            _error = e.toString().replaceFirst('ConfigurationError: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.watch<PendingActionsQueue>();
    final env = LocalBackendScope.env;
    return Scaffold(
      backgroundColor: AppColors.ivory,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            const Icon(Icons.cloud_off_outlined,
                size: 56, color: AppColors.danger),
            const SizedBox(height: 16),
            const Text(
              'Serveur temporairement indisponible',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              BackendGate.userMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, height: 1.45),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.danger, height: 1.4),
              ),
            ],
            const SizedBox(height: 20),
            PrimaryButton(
                label: 'Réessayer', loading: _busy, onPressed: _retry),
            if (!env.isProduction || BackendGate.failure != null) ...[
              const SizedBox(height: 20),
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const StatusPill(label: 'Diagnostic', tone: 'neutral'),
                    const SizedBox(height: 8),
                    Text(
                      'Environnement : ${env.label}',
                      style:
                          const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                    if (widget.detail != null || BackendGate.failure != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          (widget.detail ?? BackendGate.failure) ?? '',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Actions en attente',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Seules les actions sans conséquence financière ou juridique sont '
                    'conservées ici. Les paiements, la vérification d’identité et les '
                    'opérations d’administration ne sont jamais mises en attente : elles '
                    'échouent et doivent être relancées en ligne.',
                    style: TextStyle(
                        color: AppColors.muted, height: 1.4, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  if (pending.isEmpty)
                    const Text('Aucune action en attente.',
                        style: TextStyle(fontSize: 13))
                  else
                    for (final action in pending.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            const Icon(Icons.schedule,
                                size: 16, color: AppColors.muted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${_labelFor(action)} · ${_timeFor(action.createdAt)}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Besoin d’aide ? support@godepanne.bf',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  String _labelFor(PendingAction action) => switch (action.kind) {
        PendingActionKind.missionMessage => 'Message de mission',
        PendingActionKind.technicianAvailability => 'Disponibilité',
        PendingActionKind.technicianPreferences => 'Réglages dépanneur',
        PendingActionKind.locationPing => 'Position',
        PendingActionKind.readMarker => 'Accusé de lecture',
        PendingActionKind.other => 'Action',
      };

  String _timeFor(DateTime when) {
    final local = when.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

/// Tente de relancer l'initialisation Supabase depuis l'écran d'erreur.
Future<bool> retrySupabaseStartup() async {
  final config = SupabaseConfig(
    url: const String.fromEnvironment('SUPABASE_URL').trim(),
    publishableKey:
        const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY').trim(),
    env: LocalBackendScope.env,
  );
  try {
    config.validate();
    if (Supabase.instance.client.auth.currentSession == null) {
      // Le client existe déjà : un simple appel réseau suffit à vérifier l'accès.
      await Supabase.instance.client.from('settings').select('id').limit(1);
    }
    BackendGate.markReady();
    return true;
  } catch (e) {
    BackendGate.markUnavailable(e.toString());
    return false;
  }
}

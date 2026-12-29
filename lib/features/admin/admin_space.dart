import 'package:flutter/material.dart';

import '../../core/admin_mfa.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../models/app_user.dart';
import '../../models/app_settings.dart';
import '../../models/financial_models.dart';
import '../../models/monetization_settings.dart';
import '../../models/technician_profile.dart';
import '../../services/admin_service.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../shared/widgets/kit.dart';
import '../profile/profile_flow.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = const [
      AdminDashboardPage(),
      AdminValidationPage(),
      AdminOperationsPage(),
      AdminUsersPage(),
      ProfilePage(),
    ];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.insights_outlined), label: 'Tableau'),
          NavigationDestination(
              icon: Icon(Icons.verified_outlined), label: 'KYC'),
          NavigationDestination(
              icon: Icon(Icons.gavel_outlined), label: 'Litiges'),
          NavigationDestination(
              icon: Icon(Icons.people_outline), label: 'Comptes'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'Profil'),
        ],
      ),
    );
  }
}

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AdminService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Administration')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          StreamBuilder<Map<String, dynamic>>(
            stream: admin.watchStats(),
            builder: (context, snap) {
              final stats = snap.data ?? const <String, dynamic>{};
              return Column(
                children: [
                  _Stat('Utilisateurs', '${stats['usersCount'] ?? 0}'),
                  _Stat('Missions', '${stats['missionsCount'] ?? 0}'),
                  _Stat('Techniciens actifs',
                      '${stats['activeTechnicians'] ?? 0}'),
                  _Stat(
                    'Revenu enregistré',
                    formatFcfa((stats['revenueXof'] as num?)?.toInt() ?? 0),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          const Text(
            'Paramètres de monétisation',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          StreamBuilder<MonetizationSettings>(
            stream: admin.watchSettings(),
            initialData: const MonetizationSettings(),
            builder: (context, snap) {
              final s = snap.data ?? const MonetizationSettings();
              return SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Commission standard : ${formatRate(s.commissionRate)}'),
                    Text(
                        'Commission Premium : ${formatRate(s.premiumCommissionRate)}'),
                    Text(
                        'Premium (${s.premiumDays} j) : ${formatFcfa(s.premiumPrice)}'),
                    Text(
                        'Boost (${s.boostDays} j) : ${formatFcfa(s.boostPrice)}'),
                    Text('Plafond de dette : ${formatFcfa(s.debtLimit)}'),
                    Text('Version CGU : ${s.cguVersion}'),
                    Text(
                      'SasPay digital in-app : ${s.allowInAppDigitalSaspay ? 'Oui' : 'Non (Web pro)'}',
                    ),
                    const SizedBox(height: 12),
                    PrimaryButton(
                      label: 'Modifier les tarifs et règles',
                      secondary: true,
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => _EditSettingsPage(initial: s)),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          const _MaintenanceCard(),
        ],
      ),
    );
  }
}

/// Carte « Mode maintenance » : état courant, message libre et activation.
///
/// Toute modification exige la double authentification (`ensureAdminMfa`) :
/// le serveur la refuse sinon. Chaque changement est inscrit au journal
/// immuable `admin_actions` côté base.
class _MaintenanceCard extends StatefulWidget {
  const _MaintenanceCard();

  @override
  State<_MaintenanceCard> createState() => _MaintenanceCardState();
}

class _MaintenanceCardState extends State<_MaintenanceCard> {
  final _message = TextEditingController();
  bool _touched = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  String _horodatage(DateTime utc) {
    final t = utc.toLocal();
    String deux(int n) => n.toString().padLeft(2, '0');
    return '${deux(t.day)}/${deux(t.month)}/${t.year} '
        '${deux(t.hour)}:${deux(t.minute)}';
  }

  Future<void> _apply(bool enable) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(enable
            ? 'Activer la maintenance ?'
            : 'Désactiver la maintenance ?'),
        content: Text(enable
            ? 'Tous les clients et techniciens verront un écran de maintenance dès la validation. L\'administration garde l\'accès complet.'
            : 'L\'application redevient utilisable normalement par tout le monde.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(enable ? 'Activer' : 'Désactiver'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Action sensible : le serveur exige une session de niveau aal2. On propose
    // l'enrôlement au lieu d'afficher une erreur sèche.
    if (!await ensureAdminMfa(context)) return;
    if (!mounted) return;
    try {
      await context.read<AdminService>().setMaintenance(
            enabled: enable,
            message: _message.text.trim(),
          );
      if (mounted) {
        showNotice(context,
            enable ? 'Maintenance activée.' : 'Maintenance désactivée.');
      }
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AdminService>();
    return StreamBuilder<AppSettings>(
      stream: admin.watchAppSettings(),
      initialData: AppSettings.off,
      builder: (context, snapshot) {
        final s = snapshot.data ?? AppSettings.off;
        if (!_touched && _message.text != s.maintenanceMessage) {
          _message.text = s.maintenanceMessage;
        }
        return SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    s.maintenanceEnabled
                        ? Icons.report_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 20,
                    color: s.maintenanceEnabled
                        ? AppColors.danger
                        : AppColors.forest,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Mode maintenance',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    s.maintenanceEnabled ? 'Actif' : 'Inactif',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: s.maintenanceEnabled
                          ? AppColors.danger
                          : AppColors.forest,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                s.maintenanceEnabled
                    ? 'Clients et techniciens voient un écran de maintenance. L\'administration garde l\'accès complet.'
                    : 'L\'application fonctionne normalement. Activez pour bloquer l\'accès pendant une intervention.',
                style: const TextStyle(color: AppColors.muted, height: 1.35),
              ),
              if (s.updatedAt != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Dernière modification : ${_horodatage(s.updatedAt!)}',
                  style: const TextStyle(
                      color: AppColors.muted, fontStyle: FontStyle.italic),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _message,
                onChanged: (_) => _touched = true,
                maxLength: 280,
                decoration: const InputDecoration(
                  labelText: 'Message affiché aux utilisateurs',
                  hintText: 'Ex. : Intervention serveur, retour vers 18 h.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              PrimaryButton(
                label: s.maintenanceEnabled
                    ? 'Désactiver la maintenance'
                    : 'Activer la maintenance',
                secondary: !s.maintenanceEnabled,
                onPressed: () => _apply(!s.maintenanceEnabled),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EditSettingsPage extends StatefulWidget {
  const _EditSettingsPage({required this.initial});

  final MonetizationSettings initial;

  @override
  State<_EditSettingsPage> createState() => _EditSettingsPageState();
}

class _EditSettingsPageState extends State<_EditSettingsPage> {
  late final _commPct = TextEditingController(
      text: (widget.initial.commissionRate * 100).toStringAsFixed(1));
  late final _premCommPct = TextEditingController(
      text: (widget.initial.premiumCommissionRate * 100).toStringAsFixed(1));
  late final _premPrice =
      TextEditingController(text: '${widget.initial.premiumPrice}');
  late final _boostPrice =
      TextEditingController(text: '${widget.initial.boostPrice}');
  late final _debtLimit =
      TextEditingController(text: '${widget.initial.debtLimit}');
  late final _cguVersion =
      TextEditingController(text: widget.initial.cguVersion);
  late bool _premiumEnabled = widget.initial.premiumEnabled;
  late bool _boostEnabled = widget.initial.boostEnabled;
  late bool _allowPartial = widget.initial.allowPartialCommissionSettlement;
  bool _saving = false;

  @override
  void dispose() {
    _commPct.dispose();
    _premCommPct.dispose();
    _premPrice.dispose();
    _boostPrice.dispose();
    _debtLimit.dispose();
    _cguVersion.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cRate =
        (double.tryParse(_commPct.text.replaceAll(',', '.')) ?? 5) / 100;
    final pRate =
        (double.tryParse(_premCommPct.text.replaceAll(',', '.')) ?? 3) / 100;
    if (cRate <= 0 || cRate > 0.5 || pRate < 0 || pRate > cRate) {
      showNotice(
          context, 'Taux invalides (standard <= 50 %, premium <= standard).',
          error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await context.read<AdminService>().saveSettings(
            MonetizationSettings(
              commissionRate: cRate,
              premiumCommissionRate: pRate,
              premiumPrice:
                  int.tryParse(_premPrice.text) ?? widget.initial.premiumPrice,
              boostPrice:
                  int.tryParse(_boostPrice.text) ?? widget.initial.boostPrice,
              boostDays: widget.initial.boostDays,
              premiumDays: widget.initial.premiumDays,
              debtLimit:
                  int.tryParse(_debtLimit.text) ?? widget.initial.debtLimit,
              allowInAppDigitalSaspay: widget.initial.allowInAppDigitalSaspay,
              premiumEnabled: _premiumEnabled,
              boostEnabled: _boostEnabled,
              storeIapEnabled: widget.initial.storeIapEnabled,
              allowPartialCommissionSettlement: _allowPartial,
              premiumBenefits: widget.initial.premiumBenefits,
              boostBenefits: widget.initial.boostBenefits,
              cguVersion: _cguVersion.text.trim().isEmpty
                  ? widget.initial.cguVersion
                  : _cguVersion.text.trim(),
            ),
          );
      if (!mounted) return;
      showNotice(context, 'Paramètres enregistrés.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Modifier les paramètres')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          TextField(
            controller: _commPct,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'Taux commission standard (%)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _premCommPct,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                const InputDecoration(labelText: 'Taux commission Premium (%)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _premPrice,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(labelText: 'Prix Premium (F CFA)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _boostPrice,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Prix Boost (F CFA)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _debtLimit,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'Plafond commission due (F CFA)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cguVersion,
            decoration: const InputDecoration(labelText: 'Version CGU active'),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('Pack Premium activé'),
            value: _premiumEnabled,
            onChanged: (v) => setState(() => _premiumEnabled = v),
          ),
          SwitchListTile(
            title: const Text('Mise en avant (Boost) activée'),
            value: _boostEnabled,
            onChanged: (v) => setState(() => _boostEnabled = v),
          ),
          SwitchListTile(
            title: const Text('Autoriser le règlement partiel des commissions'),
            value: _allowPartial,
            onChanged: (v) => setState(() => _allowPartial = v),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
              label: 'Enregistrer', loading: _saving, onPressed: _save),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(value,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ],
        ),
      ),
    );
  }
}

class AdminValidationPage extends StatefulWidget {
  const AdminValidationPage({super.key});

  @override
  State<AdminValidationPage> createState() => _AdminValidationPageState();
}

class _AdminValidationPageState extends State<AdminValidationPage> {
  String _filter = 'queue';

  bool _matches(TechnicianProfile t) {
    switch (_filter) {
      case 'queue':
        return t.verificationStatus == 'pending' ||
            t.verificationStatus == 'under_review';
      case 'incomplete':
        return t.verificationStatus == 'incomplete' ||
            t.verificationStatus == 'not_submitted';
      case 'rejected':
        return t.verificationStatus == 'rejected' ||
            t.verificationStatus == 'resubmission_required';
      case 'approved':
        return t.verificationStatus == 'approved';
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dossiers KYC')),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              children: [
                for (final item in const [
                  ('queue', 'À traiter'),
                  ('incomplete', 'Incomplets'),
                  ('rejected', 'Refusés'),
                  ('approved', 'Validés'),
                  ('all', 'Tous'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item.$2),
                      selected: _filter == item.$1,
                      onSelected: (_) => setState(() => _filter = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<TechnicianProfile>>(
              stream: context.read<AdminService>().watchAllTechnicians(),
              builder: (context, snap) {
                final items = (snap.data ?? const <TechnicianProfile>[])
                    .where(_matches)
                    .toList();
                if (items.isEmpty) {
                  return const EmptyState(
                    title: 'Aucun dossier',
                    body: 'Aucun profil dans cette catégorie.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final tech = items[index];
                    return SoftCard(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              _AdminKycDetailPage(technicianId: tech.id),
                        ),
                      ),
                      child: Row(
                        children: [
                          PersonAvatar(url: tech.photoUrl, name: tech.name),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tech.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                  '${tech.city} · ${tech.services.map((id) => serviceById(id).label).join(', ')}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    StatusPill(
                                      label: kycStatusLabel(
                                          tech.verificationStatus),
                                      tone: kycStatusTone(
                                          tech.verificationStatus),
                                    ),
                                    StatusPill(
                                      label: tech.hasBothSides
                                          ? 'Recto + Verso'
                                          : 'Pièce incomplète',
                                      tone: tech.hasBothSides ? 'good' : 'warn',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              color: AppColors.muted),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminKycDetailPage extends StatefulWidget {
  const _AdminKycDetailPage({required this.technicianId});

  final String technicianId;

  @override
  State<_AdminKycDetailPage> createState() => _AdminKycDetailPageState();
}

class _AdminKycDetailPageState extends State<_AdminKycDetailPage> {
  Future<AdminKycDossier>? _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AdminService>().loadKycDossier(widget.technicianId);
  }

  Future<void> _startReview() async {
    setState(() => _busy = true);
    try {
      await context
          .read<FunctionsClient>()
          .call('startKycReview', {'uid': widget.technicianId});
      if (!mounted) return;
      showNotice(context, 'Dossier passé en cours d’analyse.');
      setState(_reload);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(String decision) async {
    final note = TextEditingController();
    final needsReason = decision != 'approved';
    final title = switch (decision) {
      'approved' => 'Valider ce dossier ?',
      'resubmission_required' => 'Demander une resoumission ?',
      _ => 'Refuser ce dossier ?',
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: needsReason
            ? TextField(
                controller: note,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Motif (obligatoire)',
                  hintText: 'Ex : verso flou ou expiré…',
                ),
              )
            : const Text(
                'Le dépanneur sera marqué comme vérifié et pourra accepter des missions.'),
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
    if (ok != true || !mounted) {
      note.dispose();
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<FunctionsClient>().call('reviewKycDossier', {
        'uid': widget.technicianId,
        'decision': decision,
        'note': note.text.trim(),
      });
      if (!mounted) return;
      showNotice(context, 'Décision enregistrée.');
      setState(_reload);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      note.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contrôle du dossier KYC')),
      body: FutureBuilder<AdminKycDossier>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const LoadingCenter();
          }
          if (snap.hasError || !snap.hasData) {
            return EmptyState(
              title: 'Erreur de chargement',
              body: '${snap.error ?? 'Dossier introuvable'}',
            );
          }
          final dossier = snap.data!;
          final tech = dossier.technician;
          final user = dossier.user;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tech.name,
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                        StatusPill(
                          label: kycStatusLabel(tech.verificationStatus),
                          tone: kycStatusTone(tech.verificationStatus),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                        'Ville : ${tech.city} · Tél : ${displayPhone(user?.phone)}'),
                    Text('E-mail : ${user?.email ?? '—'}'),
                    Text(
                        'Type déclaré : ${kycDocumentTypeLabel(tech.kycDocumentType)}'),
                    Text(
                        'Métiers : ${tech.services.map((id) => serviceById(id).label).join(', ')}'),
                    if ((tech.rejectionNote ?? '').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Dernier motif : ${tech.rejectionNote}',
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _AdminSidePreview(
                label: 'Recto (face avant)',
                path: tech.idDocumentFrontPath ?? tech.idDocumentPath,
              ),
              const SizedBox(height: 12),
              _AdminSidePreview(
                label: 'Verso (face arrière)',
                path: tech.idDocumentBackPath,
              ),
              const SizedBox(height: 16),
              if (tech.verificationStatus == 'pending') ...[
                PrimaryButton(
                  label: 'Ouvrir en analyse',
                  secondary: true,
                  loading: _busy,
                  onPressed: _startReview,
                ),
                const SizedBox(height: 10),
              ],
              PrimaryButton(
                label: 'Valider le dossier',
                loading: _busy,
                onPressed: (!tech.hasBothSides || _busy)
                    ? null
                    : () => _decide('approved'),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                label: 'Demander une resoumission',
                secondary: true,
                loading: _busy,
                onPressed:
                    _busy ? null : () => _decide('resubmission_required'),
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                label: 'Refuser',
                danger: true,
                loading: _busy,
                onPressed: _busy ? null : () => _decide('rejected'),
              ),
              if (dossier.reviews.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text(
                  'Historique des contrôles',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final r in dossier.reviews)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${r.actionLabel} · ${formatWhen(r.createdAt)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if ((r.note ?? '').isNotEmpty)
                            Text(r.note!,
                                style: const TextStyle(color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _AdminSidePreview extends StatelessWidget {
  const _AdminSidePreview({required this.label, required this.path});

  final String label;
  final String? path;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w700))),
              StatusPill(
                label: (path ?? '').isEmpty ? 'Manquant' : 'Présent',
                tone: (path ?? '').isEmpty ? 'bad' : 'good',
              ),
            ],
          ),
          if ((path ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            FutureBuilder<String>(
              future: context.read<StorageService>().downloadUrl(path!),
              builder: (context, snap) {
                final url = snap.data;
                if (url == null || !url.startsWith('http')) {
                  return const Text('Aperçu local ou en attente d’URL signée.');
                }
                return GestureDetector(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => Dialog(
                      child: InteractiveViewer(
                        child: Image.network(url, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      url,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class AdminOperationsPage extends StatelessWidget {
  const AdminOperationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final admin = context.read<AdminService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Litiges & Grand livre')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text(
            'Litiges commissions & missions',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          StreamBuilder<List<MissionDispute>>(
            stream: admin.watchDisputes(),
            builder: (context, snap) {
              final items = snap.data ?? const <MissionDispute>[];
              if (items.isEmpty) {
                return const SoftCard(child: Text('Aucun litige signalé.'));
              }
              return Column(
                children: [
                  for (final d in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                StatusPill(
                                  label: d.statusLabel,
                                  tone: d.isOpen ? 'warn' : 'good',
                                ),
                                const Spacer(),
                                Text(
                                  formatWhen(d.createdAt),
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(d.reason,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            if (d.claimedAmount != null)
                              Text(
                                  'Montant contesté : ${formatFcfa(d.claimedAmount!)}'),
                            if ((d.resolutionNote ?? '').isNotEmpty)
                              Text(
                                'Résolution : ${d.resolutionNote}',
                                style: const TextStyle(color: AppColors.muted),
                              ),
                            if (d.isOpen) ...[
                              const SizedBox(height: 8),
                              PrimaryButton(
                                label: 'Résoudre ce litige',
                                secondary: true,
                                onPressed: () => _resolve(context, d),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          const Text(
            'Dernières écritures comptables',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          StreamBuilder<List<FinancialLedgerEntry>>(
            stream: admin.watchRecentLedger(),
            builder: (context, snap) {
              final items = snap.data ?? const <FinancialLedgerEntry>[];
              if (items.isEmpty) {
                return const SoftCard(
                    child: Text('Aucune écriture comptable.'));
              }
              return Column(
                children: [
                  for (final e in items.take(25))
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
                                    e.label,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text(
                                  formatWhen(e.createdAt),
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                              ],
                            ),
                            Text(
                              'Brut : ${formatFcfa(e.grossAmount)} · Δ Commission : ${e.commissionDelta >= 0 ? '+' : ''}${formatFcfa(e.commissionDelta)}',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _resolve(BuildContext context, MissionDispute dispute) async {
    final note = TextEditingController();
    final delta = TextEditingController(text: '0');
    var nextStatus = 'resolved_adjusted';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Résoudre le litige'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: nextStatus,
                decoration: const InputDecoration(labelText: 'Décision'),
                items: const [
                  DropdownMenuItem(
                      value: 'resolved_adjusted',
                      child: Text('Ajuster la commission')),
                  DropdownMenuItem(
                      value: 'resolved_upheld',
                      child: Text('Maintenir tel quel')),
                  DropdownMenuItem(
                      value: 'rejected', child: Text('Rejeter la demande')),
                ],
                onChanged: (v) =>
                    setState(() => nextStatus = v ?? 'resolved_upheld'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: delta,
                keyboardType:
                    const TextInputType.numberWithOptions(signed: true),
                decoration: const InputDecoration(
                  labelText: 'Ajustement dette dépanneur (F CFA)',
                  helperText:
                      'Ex : -500 pour créditer/réduire la dette de 500 F CFA',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'Note de résolution'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuler')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Appliquer')),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      try {
        await context.read<FunctionsClient>().call('resolveCommissionDispute', {
          'disputeId': dispute.id,
          'status': nextStatus,
          'adjustmentDelta': int.tryParse(delta.text.trim()) ?? 0,
          'note': note.text.trim(),
        });
        if (context.mounted) showNotice(context, 'Litige clôturé.');
      } catch (e) {
        if (context.mounted) showNotice(context, '$e', error: true);
      }
    }
    note.dispose();
    delta.dispose();
  }
}

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Comptes')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              decoration: const InputDecoration(labelText: 'Rechercher'),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<AppUser>>(
              stream: context.read<AdminService>().watchUsers(),
              builder: (context, snap) {
                final items = (snap.data ?? const <AppUser>[]).where((user) {
                  if (_query.isEmpty) return true;
                  return '${user.name} ${user.email ?? ''} ${user.phone ?? ''}'
                      .toLowerCase()
                      .contains(_query);
                }).toList();
                if (items.isEmpty) {
                  return const EmptyState(
                    title: 'Aucun compte',
                    body: 'Les inscriptions apparaîtront ici.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final user = items[index];
                    return SoftCard(
                      child: Row(
                        children: [
                          PersonAvatar(url: user.photoUrl, name: user.name),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(user.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                  '${user.role} · ${user.city}',
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _toggle(context, user),
                            child: Text(user.blocked ? 'Débloquer' : 'Bloquer'),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, AppUser user) async {
    final functions = context.read<FunctionsClient>();
    // Action sensible : le serveur exige une session de niveau aal2. On propose
    // l'enrôlement au lieu d'afficher une erreur sèche.
    if (!await ensureAdminMfa(context)) return;
    try {
      await functions.call('blockUser', {
        'uid': user.id,
        'blocked': !user.blocked,
      });
      if (context.mounted) {
        showNotice(
            context, user.blocked ? 'Compte débloqué.' : 'Compte bloqué.');
      }
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }
}

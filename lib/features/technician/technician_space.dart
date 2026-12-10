import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../models/financial_models.dart';
import '../../models/mission.dart';
import '../../models/monetization_settings.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../missions/mission_flow.dart';
import '../payments/payment_flow.dart';
import '../profile/profile_flow.dart';
import '../verification/documents_page.dart';

class TechnicianShell extends StatefulWidget {
  const TechnicianShell({super.key});

  @override
  State<TechnicianShell> createState() => _TechnicianShellState();
}

class _TechnicianShellState extends State<TechnicianShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = const [
      TechnicianHomePage(),
      TechnicianJobsPage(),
      EarningsPage(),
      ProfilePage(),
    ];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Missions',
          ),
          NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            selectedIcon: Icon(Icons.payments_rounded),
            label: 'Revenus',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profil',
          ),
        ],
      ),
    );
  }
}

class TechnicianHomePage extends StatelessWidget {
  const TechnicianHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    final techService = context.read<TechnicianService>();
    return Scaffold(
      body: StreamBuilder<MonetizationSettings>(
        stream: techService.watchSettings(),
        initialData: const MonetizationSettings(),
        builder: (context, settingsSnap) {
          final settings = settingsSnap.data ?? const MonetizationSettings();
          return StreamBuilder<TechnicianProfile?>(
            stream: techService.watch(user.id),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting &&
                  !snap.hasData) {
                return const LoadingCenter();
              }
              final tech = snap.data;
              if (tech == null) {
                return const EmptyState(
                  title: 'Dossier incomplet',
                  body: 'Ouvrez le profil et enregistrez vos métiers.',
                );
              }
              final overDebtLimit = tech.commissionDue > settings.debtLimit;
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  NightHeader(
                    title: tech.available ? 'Disponible' : 'Indisponible',
                    subtitle: tech.verified
                        ? 'Les demandes ouvertes de vos métiers apparaissent ici.'
                        : 'Validez votre dossier KYC recto/verso pour passer disponible.',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Column(
                      children: [
                        if (!tech.verified)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SoftCard(
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => const DocumentsPage()),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.badge_outlined,
                                      color: AppColors.warning),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Expanded(
                                              child: Text(
                                                'Vérification d’identité',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.w700),
                                              ),
                                            ),
                                            StatusPill(
                                              label: kycStatusLabel(
                                                  tech.verificationStatus),
                                              tone: kycStatusTone(
                                                  tech.verificationStatus),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          tech.hasBothSides
                                              ? 'Touchez pour suivre ou soumettre votre dossier recto/verso.'
                                              : 'Téléversez le recto et le verso de votre pièce.',
                                          style: const TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (overDebtLimit)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SoftCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const StatusPill(
                                      label: 'Plafond dépassé', tone: 'bad'),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Votre commission due (${formatFcfa(tech.commissionDue)}) dépasse le plafond (${formatFcfa(settings.debtLimit)}). Réglez tout ou partie de ce solde pour redevenir disponible.',
                                    style: const TextStyle(height: 1.4),
                                  ),
                                  const SizedBox(height: 10),
                                  PrimaryButton(
                                    label: 'Régler maintenant',
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => const PaymentPage(
                                            kind: 'commission_settlement'),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (tech.isPremium || tech.isFeatured)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SoftCard(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        if (tech.isPremium)
                                          StatusPill(
                                            label:
                                                'Premium jusqu’au ${formatWhen(tech.premiumUntil)}',
                                            tone: 'good',
                                          ),
                                        if (tech.isFeatured)
                                          StatusPill(
                                            label:
                                                'Mis en avant jusqu’au ${formatWhen(tech.featuredUntil)}',
                                            tone: 'live',
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        SoftCard(
                          child: Column(
                            children: [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title:
                                    const Text('Disponible pour des missions'),
                                value: tech.available,
                                onChanged: (value) async {
                                  final technicians =
                                      context.read<TechnicianService>();
                                  try {
                                    await technicians.setAvailability(
                                        user.id, value);
                                  } catch (e) {
                                    if (context.mounted)
                                      showNotice(context, '$e', error: true);
                                  }
                                },
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                    'Rayon d’intervention : ${tech.zoneRadiusKm.round()} km'),
                              ),
                              Slider(
                                value:
                                    tech.zoneRadiusKm.clamp(1, 80).toDouble(),
                                min: 1,
                                max: 80,
                                onChanged: (value) {},
                                onChangeEnd: (value) async {
                                  if (tech.lat == null || tech.lng == null) {
                                    if (context.mounted) {
                                      showNotice(
                                        context,
                                        'Mettez d’abord à jour votre position.',
                                        error: true,
                                      );
                                    }
                                    return;
                                  }
                                  final technicians =
                                      context.read<TechnicianService>();
                                  try {
                                    await technicians.updateZone(
                                      uid: user.id,
                                      radiusKm: value,
                                      lat: tech.lat!,
                                      lng: tech.lng!,
                                      city: tech.city,
                                    );
                                  } catch (e) {
                                    if (context.mounted)
                                      showNotice(context, '$e', error: true);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        PrimaryButton(
                          label: 'Mettre à jour ma position',
                          secondary: true,
                          icon: Icons.my_location,
                          onPressed: () async {
                            final places = context.read<LocationProvider>();
                            await places.refresh(uid: user.id);
                            if (!context.mounted) return;
                            if (places.error != null) {
                              showNotice(context, places.error!, error: true);
                              return;
                            }
                            final technicians =
                                context.read<TechnicianService>();
                            try {
                              await technicians.updateZone(
                                uid: user.id,
                                radiusKm: tech.zoneRadiusKm,
                                lat: places.lat,
                                lng: places.lng,
                                city: places.city,
                              );
                              if (context.mounted)
                                showNotice(context, 'Zone mise à jour.');
                            } catch (e) {
                              if (context.mounted)
                                showNotice(context, '$e', error: true);
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                        PrimaryButton(
                          label: 'Documents de vérification (KYC)',
                          secondary: true,
                          icon: Icons.badge_outlined,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const DocumentsPage()),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Demandes ouvertes',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                  StreamBuilder<List<Mission>>(
                    stream:
                        context.read<MissionService>().watchOpenBroadcasts(),
                    builder: (context, missionSnap) {
                      final items = (missionSnap.data ?? const <Mission>[])
                          .where((mission) =>
                              tech.services.contains(mission.serviceType))
                          .toList();
                      if (items.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(20),
                          child: SoftCard(
                              child: Text(
                                  'Aucune demande compatible pour le moment.')),
                        );
                      }
                      return Column(
                        children: [
                          for (final mission in items)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                              child: _JobCard(mission: mission),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class TechnicianJobsPage extends StatelessWidget {
  const TechnicianJobsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      appBar: AppBar(title: const Text('Mes missions')),
      body: StreamBuilder<List<Mission>>(
        stream: context.read<MissionService>().watchTechnician(user.id),
        builder: (context, snap) {
          final items = snap.data ?? const <Mission>[];
          if (items.isEmpty) {
            return const EmptyState(
              title: 'Aucune mission assignée',
              body:
                  'Les missions que vous acceptez apparaîtront ici, avec leur historique.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _JobCard(mission: items[index]),
          );
        },
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.mission});

  final Mission mission;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => MissionDetailPage(missionId: mission.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            serviceById(mission.serviceType).label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(mission.description,
              maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          // Avant acceptation : quartier seul, jamais l'adresse ni l'appel direct.
          Row(
            children: [
              const Icon(Icons.place_outlined,
                  size: 14, color: AppColors.muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  mission.exactAddressVisible
                      ? (mission.address.isNotEmpty
                          ? mission.address
                          : mission.city)
                      : 'Secteur approximatif · ${mission.city}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            formatWhen(mission.createdAt),
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          StatusPill(
            label: missionStatusLabel(mission.status),
            tone: mission.isActive ? 'live' : 'neutral',
          ),
        ],
      ),
    );
  }
}

class EarningsPage extends StatelessWidget {
  const EarningsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    final techService = context.read<TechnicianService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Revenus & commissions')),
      body: StreamBuilder<MonetizationSettings>(
        stream: techService.watchSettings(),
        initialData: const MonetizationSettings(),
        builder: (context, settingsSnap) {
          final settings = settingsSnap.data ?? const MonetizationSettings();
          return StreamBuilder<TechnicianProfile?>(
            stream: techService.watch(user.id),
            builder: (context, techSnap) {
              final tech = techSnap.data;
              final activeRate = (tech?.isPremium == true)
                  ? settings.premiumCommissionRate
                  : settings.commissionRate;
              final due = tech?.commissionDue ?? 0;
              final debtProgress = settings.debtLimit > 0
                  ? (due / settings.debtLimit).clamp(0.0, 1.0)
                  : 0.0;

              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Revenus nets cumulés',
                                style: TextStyle(color: AppColors.muted),
                              ),
                            ),
                            StatusPill(
                              label: 'Taux ${formatRate(activeRate)}',
                              tone:
                                  tech?.isPremium == true ? 'good' : 'neutral',
                            ),
                          ],
                        ),
                        PriceLabel(tech?.totalEarnings ?? 0, size: 30),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Commission due (espèces)',
                                style: TextStyle(color: AppColors.muted),
                              ),
                            ),
                            Text(
                              '${formatFcfa(due)} / ${formatFcfa(settings.debtLimit)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: due > settings.debtLimit
                                    ? AppColors.danger
                                    : AppColors.ink,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: debtProgress,
                            minHeight: 8,
                            backgroundColor: AppColors.line,
                            color: due > settings.debtLimit
                                ? AppColors.danger
                                : AppColors.emeraldDeep,
                          ),
                        ),
                        if (due >= AppConfig.minPayment) ...[
                          const SizedBox(height: 12),
                          PrimaryButton(
                            label: 'Régler ma commission via SasPay',
                            icon: Icons.payments_outlined,
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PaymentPage(
                                  kind: 'commission_settlement',
                                  initialAmount: due,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  PrimaryButton(
                    label: 'Visibilité & avantages',
                    secondary: true,
                    icon: Icons.workspace_premium_outlined,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const VisibilityPage()),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Journal financier',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<List<FinancialLedgerEntry>>(
                    stream: techService.watchLedger(user.id),
                    builder: (context, ledgerSnap) {
                      final entries =
                          ledgerSnap.data ?? const <FinancialLedgerEntry>[];
                      if (entries.isEmpty) {
                        return const SoftCard(
                          child: Text(
                              'Aucune écriture comptable enregistrée pour le moment.'),
                        );
                      }
                      return Column(
                        children: [
                          for (final entry in entries.take(25))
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
                                            entry.label,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                        Text(
                                          formatWhen(entry.createdAt),
                                          style: const TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Brut : ${formatFcfa(entry.grossAmount)} · Commission : ${entry.commissionDelta >= 0 ? '+' : ''}${formatFcfa(entry.commissionDelta)}',
                                      style: const TextStyle(
                                          color: AppColors.muted, fontSize: 13),
                                    ),
                                    if (entry.balanceAfter != null)
                                      Text(
                                        'Solde dû après opération : ${formatFcfa(entry.balanceAfter!)}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.muted),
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
              );
            },
          );
        },
      ),
    );
  }
}

class VisibilityPage extends StatelessWidget {
  const VisibilityPage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id ?? '';
    final techService = context.read<TechnicianService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Visibilité & avantages')),
      body: StreamBuilder<MonetizationSettings>(
        stream: techService.watchSettings(),
        initialData: const MonetizationSettings(),
        builder: (context, settingsSnap) {
          final s = settingsSnap.data ?? const MonetizationSettings();
          return StreamBuilder<TechnicianProfile?>(
            stream: techService.watch(uid),
            builder: (context, techSnap) {
              final tech = techSnap.data;
              return StreamBuilder<List<TechnicianEntitlement>>(
                stream: techService.watchEntitlements(uid),
                builder: (context, entSnap) {
                  final entitlements =
                      entSnap.data ?? const <TechnicianEntitlement>[];
                  // App Store : aucun prix, aucun renvoi vers un achat web pour un
                  // avantage numérique (règle 3.1.1). Les offres restent visibles
                  // avec leur statut, sans montant ni bouton d'achat hors app.
                  final hideDigitalOffers = AppConfig.isIos;
                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      // Lot 4 : plus aucun bouton d'achat dans l'application mobile.
                      // Les packs numériques (Premium, mise en avant) sont vendus depuis
                      // l'espace professionnel web ; ici on n'affiche que l'état des
                      // avantages. Aucun prix, aucun lien de paiement (règle 3.1.1).
                      if (!hideDigitalOffers)
                        const SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StatusPill(
                                  label: 'Gestion via espace web pro',
                                  tone: 'live'),
                              SizedBox(height: 8),
                              Text(
                                'Les options numériques (Premium et Mise en avant) ne sont pas vendues dans l’application. Elles sont activées depuis votre espace professionnel sur le web et synchronisées automatiquement ici. Contact : support@godepanne.bf.',
                                style: TextStyle(height: 1.45),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      if (s.premiumEnabled)
                        SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Pack Premium',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 17),
                                    ),
                                  ),
                                  StatusPill(
                                    label: tech?.isPremium == true
                                        ? 'Actif'
                                        : 'Inactif',
                                    tone: tech?.isPremium == true
                                        ? 'good'
                                        : 'neutral',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                hideDigitalOffers
                                    ? '${s.premiumDays} jours · Commission réduite à ${formatRate(s.premiumCommissionRate)}'
                                    : '${formatFcfa(s.premiumPrice)} / ${s.premiumDays} jours · Commission réduite à ${formatRate(s.premiumCommissionRate)}',
                                style: const TextStyle(
                                    color: AppColors.emeraldDeep,
                                    fontWeight: FontWeight.w700),
                              ),
                              if (tech?.isPremium == true)
                                Text(
                                  'Valable jusqu’au ${formatWhen(tech!.premiumUntil)}',
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 13),
                                ),
                              const SizedBox(height: 8),
                              for (final line in s.premiumBenefits)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text('• $line',
                                      style: const TextStyle(height: 1.35)),
                                ),
                            ],
                          ),
                        ),
                      if (s.boostEnabled) ...[
                        const SizedBox(height: 12),
                        SoftCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Mise en avant (Boost)',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 17),
                                    ),
                                  ),
                                  StatusPill(
                                    label: tech?.isFeatured == true
                                        ? 'Actif'
                                        : 'Inactif',
                                    tone: tech?.isFeatured == true
                                        ? 'live'
                                        : 'neutral',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                hideDigitalOffers
                                    ? '${s.boostDays} jours'
                                    : '${formatFcfa(s.boostPrice)} / ${s.boostDays} jours',
                                style: const TextStyle(
                                    color: AppColors.emeraldDeep,
                                    fontWeight: FontWeight.w700),
                              ),
                              if (tech?.isFeatured == true)
                                Text(
                                  'Valable jusqu’au ${formatWhen(tech!.featuredUntil)}',
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 13),
                                ),
                              const SizedBox(height: 8),
                              for (final line in s.boostBenefits)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text('• $line',
                                      style: const TextStyle(height: 1.35)),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      const Text(
                        'Historique des avantages',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      if (entitlements.isEmpty)
                        const SoftCard(
                            child: Text('Aucun pack activé sur ce compte.'))
                      else
                        for (final e in entitlements)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: SoftCard(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(e.kindLabel,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        Text(
                                          '${e.sourceLabel} · Expire : ${formatWhen(e.expiresAt)}',
                                          style: const TextStyle(
                                              color: AppColors.muted,
                                              fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  StatusPill(
                                    label: e.isCurrentlyActive
                                        ? 'Actif'
                                        : 'Expiré',
                                    tone: e.isCurrentlyActive
                                        ? 'good'
                                        : 'neutral',
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

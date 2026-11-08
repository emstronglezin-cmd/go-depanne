import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';
import '../mission/payment_screen.dart';

class EarningsScreen extends StatelessWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id;
    if (uid == null) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(title: const Text('Revenus')),
      body: StreamBuilder(
        stream: context.read<TechnicianService>().watch(uid),
        builder: (context, techSnap) {
          final tech = techSnap.data;
          return StreamBuilder<List<Mission>>(
            stream: context.read<MissionService>().watchTechnician(uid),
            builder: (context, snap) {
              final done = (snap.data ?? const <Mission>[])
                  .where((m) => m.status == 'completed')
                  .toList();
              final paid = done.where((m) =>
                  m.paymentStatus == 'paid' || m.paymentStatus == 'cash');
              final sum =
                  paid.fold<int>(0, (total, m) => total + m.billablePrice);
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  GdCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Encaissé sur les missions terminées',
                            style: TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 6),
                        PriceText(tech?.totalEarnings ?? sum, size: 30),
                        const SizedBox(height: 8),
                        Text(
                            'Commission due : ${formatFcfa(tech?.commissionDue ?? 0)}'),
                      ],
                    ),
                  ),
                  if ((tech?.commissionDue ?? 0) > 0) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Réglez la commission pour continuer à accepter des missions au-delà du plafond.',
                      style: TextStyle(color: AppColors.muted, height: 1.35),
                    ),
                    const SizedBox(height: 8),
                    if (done.isNotEmpty)
                      GdButton(
                        label: 'Payer la commission',
                        onPressed: () {
                          final due = done.where(
                            (m) =>
                                m.paymentStatus == 'cash' && !m.commissionPaid,
                          );
                          final target = due.isEmpty ? done.first : due.first;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PaymentScreen(
                                  missionId: target.id, kind: 'commission'),
                            ),
                          );
                        },
                      ),
                  ],
                  const SizedBox(height: 18),
                  const SectionTitle('Historique'),
                  const SizedBox(height: 8),
                  if (done.isEmpty)
                    const Text('Les interventions terminées apparaîtront ici.')
                  else
                    for (final mission in done)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GdCard(
                          child: Row(
                            children: [
                              Expanded(
                                  child: Text(mission.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis)),
                              const SizedBox(width: 8),
                              Text(formatFcfa(mission.billablePrice),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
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

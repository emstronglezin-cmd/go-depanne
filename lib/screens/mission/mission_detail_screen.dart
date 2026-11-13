import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/ui.dart';
import 'chat_screen.dart';
import 'payment_screen.dart';
import 'rating_screen.dart';

class MissionDetailScreen extends StatelessWidget {
  const MissionDetailScreen({super.key, required this.missionId});

  final String missionId;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return StreamBuilder(
      stream: context.read<MissionService>().watchOne(missionId),
      builder: (context, snap) {
        final mission = snap.data;
        if (mission == null) {
          return const Scaffold(
            body: Center(
                child: CircularProgressIndicator(color: AppColors.forest)),
          );
        }
        final service = serviceById(mission.serviceType);
        final isClient = user?.id == mission.clientId;
        final isTech =
            user?.id == mission.technicianId || (user?.isTechnician ?? false);
        return Scaffold(
          appBar: AppBar(title: Text(service.label)),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Row(
                children: [
                  StatusChip(status: mission.status),
                  const SizedBox(width: 8),
                  StatusChip(status: mission.paymentStatus),
                ],
              ),
              const SizedBox(height: 14),
              Text(mission.description,
                  style: const TextStyle(
                      fontSize: 18, height: 1.4, fontWeight: FontWeight.w600)),
              if ((mission.photoUrl ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                FutureBuilder<String>(
                  future: context
                      .read<StorageService>()
                      .downloadUrl(mission.photoUrl!),
                  builder: (context, snap) {
                    final url = snap.data;
                    if (url == null || !url.startsWith('http')) {
                      return const SizedBox.shrink();
                    }
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.network(
                        url,
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 8),
              Text(mission.address,
                  style: const TextStyle(color: AppColors.muted)),
              Text(formatWhen(mission.createdAt),
                  style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              const SizedBox(height: 16),
              GdCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Montant',
                        style: TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 4),
                    PriceText(mission.billablePrice, size: 28),
                    if (mission.agreedPrice != null)
                      const Text('Confirmé par le dépanneur',
                          style: TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 8),
                    Text(
                      'Commission plateforme : ${formatFcfa(mission.commissionAmount == 0 ? commissionOf(mission.billablePrice, 0.10) : mission.commissionAmount)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (mission.clientPhone != null ||
                  mission.technicianPhone != null) ...[
                const SizedBox(height: 12),
                if (isTech && mission.clientPhone != null)
                  _CallTile(
                      label: 'Appeler ${mission.clientName}',
                      phone: mission.clientPhone!),
                if (isClient && mission.technicianPhone != null)
                  _CallTile(
                      label:
                          'Appeler ${mission.technicianName ?? 'le dépanneur'}',
                      phone: mission.technicianPhone!),
              ],
              const SizedBox(height: 16),
              if (mission.status != 'pending' && mission.technicianId != null)
                GdButton(
                  label: 'Ouvrir le chat',
                  icon: Icons.chat_bubble_outline,
                  secondary: true,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ChatScreen(missionId: mission.id)),
                  ),
                ),
              const SizedBox(height: 10),
              if (user?.isTechnician == true &&
                  mission.status == 'pending' &&
                  (mission.technicianId == null ||
                      mission.technicianId == user!.id))
                _RespondBox(mission: mission),
              if (isTech &&
                  mission.technicianId == user?.id &&
                  mission.isActive)
                _StatusBox(mission: mission),
              if (isClient &&
                  (mission.status == 'pending' || mission.status == 'accepted'))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: GdButton(
                    label: 'Annuler la demande',
                    danger: true,
                    onPressed: () => _cancel(context, mission.id),
                  ),
                ),
              if (mission.status == 'completed') ...[
                const SizedBox(height: 10),
                if (mission.paymentStatus != 'paid' &&
                    mission.paymentStatus != 'cash')
                  GdButton(
                    label: isClient
                        ? 'Payer l’intervention'
                        : 'Encaisser / commission',
                    icon: Icons.payments_outlined,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PaymentScreen(
                          missionId: mission.id,
                          kind: isClient ? 'mission_full' : 'commission',
                        ),
                      ),
                    ),
                  ),
                if (isClient && mission.rating == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: GdButton(
                      label: 'Noter le dépanneur',
                      secondary: true,
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                RatingScreen(missionId: mission.id)),
                      ),
                    ),
                  ),
                if (mission.rating != null) ...[
                  const SizedBox(height: 12),
                  RatingStars(value: mission.rating!.toDouble(), size: 22),
                  if ((mission.review ?? '').isNotEmpty)
                    Text(mission.review!, style: const TextStyle(height: 1.35)),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _cancel(BuildContext context, String id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Annuler ?'),
        content: TextField(
            controller: reason,
            decoration: const InputDecoration(labelText: 'Motif')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Non')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Annuler la demande')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<FunctionsClient>().call('updateMissionStatus', {
        'missionId': id,
        'status': 'cancelled',
        'reason': reason.text,
      });
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
    reason.dispose();
  }
}

class _CallTile extends StatelessWidget {
  const _CallTile({required this.label, required this.phone});
  final String label;
  final String phone;

  @override
  Widget build(BuildContext context) {
    return GdCard(
      onTap: () => launchUrl(Uri.parse('tel:$phone')),
      child: Row(
        children: [
          const Icon(Icons.call_outlined, color: AppColors.forest),
          const SizedBox(width: 10),
          Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(displayPhone(phone),
              style: const TextStyle(color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _RespondBox extends StatefulWidget {
  const _RespondBox({required this.mission});
  final Mission mission;

  @override
  State<_RespondBox> createState() => _RespondBoxState();
}

class _RespondBoxState extends State<_RespondBox> {
  late final _price =
      TextEditingController(text: '${widget.mission.indicativePrice}');
  bool _loading = false;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _respond(bool accept) async {
    setState(() => _loading = true);
    try {
      await context.read<FunctionsClient>().call('respondToMission', {
        'missionId': widget.mission.id,
        'accept': accept,
        'agreedPrice':
            int.tryParse(_price.text.replaceAll(RegExp(r'\D'), '')) ??
                widget.mission.indicativePrice,
      });
      if (mounted) {
        showAppSnack(
          context,
          accept ? 'Mission acceptée.' : 'Mission refusée.',
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextField(
          controller: _price,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Prix confirmé (F CFA)'),
        ),
        const SizedBox(height: 10),
        GdButton(
            label: 'Accepter la mission',
            loading: _loading,
            onPressed: () => _respond(true)),
        const SizedBox(height: 8),
        GdButton(
            label: 'Refuser',
            secondary: true,
            onPressed: _loading ? null : () => _respond(false)),
      ],
    );
  }
}

class _StatusBox extends StatelessWidget {
  const _StatusBox({required this.mission});
  final Mission mission;

  Future<void> _set(BuildContext context, String status) async {
    try {
      await context.read<FunctionsClient>().call('updateMissionStatus', {
        'missionId': mission.id,
        'status': status,
      });
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 10),
        if (mission.status == 'accepted')
          GdButton(
              label: 'Je suis en route',
              onPressed: () => _set(context, 'en_route')),
        if (mission.status == 'en_route')
          GdButton(
              label: 'Intervention commencée',
              onPressed: () => _set(context, 'in_progress')),
        if (mission.status == 'in_progress')
          GdButton(
              label: 'Marquer comme terminée',
              onPressed: () => _set(context, 'completed')),
      ],
    );
  }
}

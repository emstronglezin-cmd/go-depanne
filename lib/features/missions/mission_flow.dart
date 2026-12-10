import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../models/financial_models.dart';
import '../../models/mission.dart';
import '../../models/monetization_settings.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../payments/payment_flow.dart';

class CreateMissionPage extends StatefulWidget {
  const CreateMissionPage(
      {super.key, required this.serviceId, this.technicianId});

  final String serviceId;
  final String? technicianId;

  @override
  State<CreateMissionPage> createState() => _CreateMissionPageState();
}

class _CreateMissionPageState extends State<CreateMissionPage> {
  late String _serviceId = widget.serviceId;
  late int _price = serviceById(widget.serviceId).price;
  final _description = TextEditingController();
  final _address = TextEditingController();
  bool _loading = false;
  XFile? _photo;

  @override
  void dispose() {
    _description.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    final user = context.read<AuthProvider>().user;
    final location = context.read<LocationProvider>();
    await location.refresh(uid: user?.id);
    if (!mounted) return;
    if (location.error != null) {
      showNotice(context, location.error!, error: true);
      return;
    }
    if ((location.address ?? '').isNotEmpty) _address.text = location.address!;
    showNotice(context, 'Position récupérée.');
  }

  Future<void> _pickPhoto() async {
    final storage = context.read<StorageService>();
    try {
      final file = await storage.pickImage();
      if (file == null || !mounted) return;
      setState(() => _photo = file);
      showNotice(context, 'Photo prête. Elle sera envoyée avec la demande.');
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _send() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    if (_description.text.trim().length < 8) {
      showNotice(context, 'Décrivez le problème en au moins 8 caractères.',
          error: true);
      return;
    }
    final location = context.read<LocationProvider>();
    if (!location.ready) {
      showNotice(
          context, 'Autorisez la localisation avant d’envoyer la demande.',
          error: true);
      return;
    }
    setState(() => _loading = true);
    final missions = context.read<MissionService>();
    final storage = context.read<StorageService>();
    try {
      final id = await missions.create(
        clientId: user.id,
        clientName: user.name,
        serviceType: _serviceId,
        description: _description.text,
        address:
            _address.text.trim().isEmpty ? user.city : _address.text.trim(),
        city: location.city,
        lat: location.lat,
        lng: location.lng,
        indicativePrice: _price,
        technicianId: widget.technicianId,
      );
      if (_photo != null) {
        final uploaded = await storage.uploadIssuePhoto(id, _photo!);
        await missions.attachPhoto(id, uploaded);
      }
      if (!mounted) return;
      showNotice(context, 'Demande envoyée.');
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => MissionDetailPage(missionId: id)),
      );
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle demande')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _serviceId,
            decoration: const InputDecoration(labelText: 'Métier'),
            items: [
              for (final service in serviceCatalog)
                DropdownMenuItem(value: service.id, child: Text(service.label)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _serviceId = value;
                _price = serviceById(value).price;
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Que se passe-t-il ?'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            decoration: const InputDecoration(labelText: 'Adresse ou repère'),
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'Utiliser ma position',
            secondary: true,
            icon: Icons.my_location,
            onPressed: _locate,
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            label: _photo == null ? 'Ajouter une photo' : 'Photo ajoutée',
            secondary: true,
            icon: Icons.photo_outlined,
            onPressed: _pickPhoto,
          ),
          const SizedBox(height: 12),
          Text('Prix indicatif : ${formatFcfa(_price)}'),
          Slider(
            value: _price.toDouble(),
            min: 1000,
            max: 50000,
            divisions: 49,
            label: '$_price',
            onChanged: (value) => setState(() => _price = value.round()),
          ),
          const SizedBox(height: 8),
          PrimaryButton(
              label: 'Envoyer la demande', loading: _loading, onPressed: _send),
        ],
      ),
    );
  }
}

class MissionDetailPage extends StatelessWidget {
  const MissionDetailPage({super.key, required this.missionId});

  final String missionId;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final techService = context.read<TechnicianService>();
    return StreamBuilder<MonetizationSettings>(
      stream: techService.watchSettings(),
      initialData: const MonetizationSettings(),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data ?? const MonetizationSettings();
        return StreamBuilder(
          stream: context.read<MissionService>().watchOne(missionId),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData) {
              return const Scaffold(body: LoadingCenter());
            }
            final mission = snap.data;
            if (mission == null) {
              return Scaffold(
                appBar: AppBar(title: const Text('Mission')),
                body: const EmptyState(
                  title: 'Mission introuvable',
                  body:
                      'Elle n’existe plus, ou vous n’êtes pas autorisé à la voir.',
                ),
              );
            }
            final service = serviceById(mission.serviceType);
            final isClient = user?.id == mission.clientId;
            final isAssigned = user?.id == mission.technicianId;

            return StreamBuilder<TechnicianProfile?>(
              stream: mission.technicianId != null
                  ? techService.watch(mission.technicianId!)
                  : const Stream<TechnicianProfile?>.empty(),
              builder: (context, techSnap) {
                final tech = techSnap.data;
                final activeRate = tech != null && tech.isPremium
                    ? settings.premiumCommissionRate
                    : settings.commissionRate;
                final expectedCommission = mission.commissionAmount > 0
                    ? mission.commissionAmount
                    : commissionOf(mission.billablePrice, activeRate);

                return Scaffold(
                  appBar: AppBar(title: Text(service.label)),
                  body: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatusPill(
                            label: missionStatusLabel(mission.status),
                            tone: mission.isActive ? 'live' : 'neutral',
                          ),
                          StatusPill(
                            label: paymentStatusLabel(mission.paymentStatus),
                            tone: mission.paymentStatus == 'paid'
                                ? 'good'
                                : mission.paymentStatus == 'cash'
                                    ? 'warn'
                                    : 'neutral',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        mission.description,
                        style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            height: 1.3),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        mission.exactAddressVisible
                            ? '${mission.address} · ${mission.city}'
                            : mission.displayAddress,
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      Text(formatWhen(mission.createdAt),
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 13)),
                      const SizedBox(height: 14),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Montant convenu',
                                style: TextStyle(color: AppColors.muted)),
                            PriceLabel(mission.billablePrice, size: 28),
                            const SizedBox(height: 4),
                            Text(
                              'Commission (${formatRate(activeRate)}) : ${formatFcfa(expectedCommission)}',
                              style: const TextStyle(color: AppColors.muted),
                            ),
                            if (mission.paymentStatus == 'cash')
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  mission.commissionPaid
                                      ? 'Commission réglée.'
                                      : 'Payée en espèces · Commission ajoutée au solde dû du dépanneur.',
                                  style: const TextStyle(
                                      color: AppColors.warning,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (isAssigned && mission.canCallClient)
                        _Call(
                            label: 'Appeler ${mission.clientName}',
                            phone: mission.clientPhone!),
                      if (mission.exactAddressVisible && mission.isActive)
                        _LocationShareCard(mission: mission),
                      if (isClient &&
                          (mission.technicianPhone ?? '').isNotEmpty)
                        _Call(
                          label:
                              'Appeler ${mission.technicianName ?? 'le technicien'}',
                          phone: mission.technicianPhone!,
                        ),
                      if (mission.status != 'pending' &&
                          mission.technicianId != null) ...[
                        const SizedBox(height: 10),
                        PrimaryButton(
                          label: 'Ouvrir la conversation',
                          secondary: true,
                          icon: Icons.chat_bubble_outline,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    ChatPage(missionId: mission.id)),
                          ),
                        ),
                      ],
                      if (user?.isTechnician == true &&
                          mission.status == 'pending' &&
                          (mission.technicianId == null || isAssigned))
                        _Respond(mission: mission),
                      if (isAssigned && mission.isActive)
                        _StatusActions(mission: mission),
                      if (isClient &&
                          (mission.status == 'pending' ||
                              mission.status == 'accepted')) ...[
                        const SizedBox(height: 10),
                        PrimaryButton(
                          label: 'Annuler la demande',
                          danger: true,
                          onPressed: () => _cancel(context, mission.id),
                        ),
                      ],
                      if (mission.status == 'completed') ...[
                        const SizedBox(height: 10),
                        if (mission.paymentStatus != 'paid' &&
                            mission.paymentStatus != 'cash') ...[
                          if (isClient)
                            PrimaryButton(
                              label: 'Payer via SasPay (Mobile Money)',
                              icon: Icons.payments_outlined,
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PaymentPage(
                                    missionId: mission.id,
                                    kind: 'mission',
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          PrimaryButton(
                            label: isAssigned
                                ? 'Confirmer paiement en espèces reçu'
                                : 'J’ai payé en espèces',
                            secondary: isClient,
                            icon: Icons.money_outlined,
                            onPressed: () => _declareCash(context, mission.id),
                          ),
                        ],
                        if (isAssigned &&
                            mission.paymentStatus == 'cash' &&
                            !mission.commissionPaid) ...[
                          const SizedBox(height: 8),
                          PrimaryButton(
                            label: 'Régler ma commission via SasPay',
                            icon: Icons.account_balance_wallet_outlined,
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PaymentPage(
                                  kind: 'commission_settlement',
                                  missionId: mission.id,
                                  initialAmount: expectedCommission,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (isClient && mission.rating == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: PrimaryButton(
                              label: 'Noter l’intervention',
                              secondary: true,
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        RatingPage(missionId: mission.id)),
                              ),
                            ),
                          ),
                        if (isClient || isAssigned) ...[
                          const SizedBox(height: 10),
                          PrimaryButton(
                            label: 'Signaler un litige',
                            secondary: true,
                            icon: Icons.flag_outlined,
                            onPressed: () => _openDispute(context, mission),
                          ),
                        ],
                        const SizedBox(height: 16),
                        StreamBuilder<List<MissionDispute>>(
                          stream: techService.watchMissionDisputes(mission.id),
                          builder: (context, dispSnap) {
                            final disputes =
                                dispSnap.data ?? const <MissionDispute>[];
                            if (disputes.isEmpty)
                              return const SizedBox.shrink();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Litiges enregistrés',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 8),
                                for (final d in disputes)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: SoftCard(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              StatusPill(
                                                label: d.statusLabel,
                                                tone:
                                                    d.isOpen ? 'warn' : 'good',
                                              ),
                                              const Spacer(),
                                              Text(
                                                formatWhen(d.createdAt),
                                                style: const TextStyle(
                                                    color: AppColors.muted,
                                                    fontSize: 12),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(d.reason),
                                          if ((d.resolutionNote ?? '')
                                              .isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              'Décision : ${d.resolutionNote}',
                                              style: const TextStyle(
                                                  color: AppColors.muted,
                                                  fontSize: 13),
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
                      ],
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _declareCash(BuildContext context, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Paiement en espèces ?'),
        content: const Text(
          'Cette action enregistre un règlement en espèces sur place et calcule la commission due.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Non')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context
          .read<FunctionsClient>()
          .call('declareCashPayment', {'missionId': id});
      if (context.mounted)
        showNotice(context, 'Paiement en espèces enregistré.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _openDispute(BuildContext context, Mission mission) async {
    final reason = TextEditingController();
    final amountCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Signaler un litige'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: reason,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Motif du litige',
                hintText: 'Ex : montant contesté, prestation incomplète…',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Montant réel contesté (facultatif, F CFA)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      try {
        final claimed =
            int.tryParse(amountCtrl.text.replaceAll(RegExp(r'\D'), ''));
        await context.read<FunctionsClient>().call('openCommissionDispute', {
          'missionId': mission.id,
          'reason': reason.text.trim(),
          if (claimed != null) 'claimedAmount': claimed,
        });
        if (context.mounted) {
          showNotice(context, 'Litige transmis à l’administration.');
        }
      } catch (e) {
        if (context.mounted) showNotice(context, '$e', error: true);
      }
    }
    reason.dispose();
    amountCtrl.dispose();
  }

  Future<void> _cancel(BuildContext context, String id) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Annuler la demande ?'),
        content: TextField(
            controller: reason,
            decoration: const InputDecoration(labelText: 'Motif')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Non')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Annuler')),
        ],
      ),
    );
    if (ok != true || !context.mounted) {
      reason.dispose();
      return;
    }
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('updateMissionStatus', {
        'missionId': id,
        'status': 'cancelled',
        'reason': reason.text,
      });
      if (context.mounted) showNotice(context, 'Demande annulée.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
    reason.dispose();
  }
}

class _Call extends StatelessWidget {
  const _Call({required this.label, required this.phone});

  final String label;
  final String phone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SoftCard(
        onTap: () => launchUrl(Uri.parse('tel:$phone')),
        child: Row(
          children: [
            const Icon(Icons.call_outlined, color: AppColors.emeraldDeep),
            const SizedBox(width: 10),
            Expanded(
                child: Text(label,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            Text(displayPhone(phone),
                style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
    );
  }
}

class _Respond extends StatefulWidget {
  const _Respond({required this.mission});

  final Mission mission;

  @override
  State<_Respond> createState() => _RespondState();
}

class _RespondState extends State<_Respond> {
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
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('respondToMission', {
        'missionId': widget.mission.id,
        'accept': accept,
        'agreedPrice':
            int.tryParse(_price.text.replaceAll(RegExp(r'\D'), '')) ??
                widget.mission.indicativePrice,
      });
      if (mounted)
        showNotice(context, accept ? 'Mission acceptée.' : 'Mission refusée.');
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(labelText: 'Prix confirmé (F CFA)'),
          ),
          const SizedBox(height: 10),
          PrimaryButton(
              label: 'Accepter',
              loading: _loading,
              onPressed: () => _respond(true)),
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'Refuser',
            secondary: true,
            onPressed: _loading ? null : () => _respond(false),
          ),
        ],
      ),
    );
  }
}

class _StatusActions extends StatelessWidget {
  const _StatusActions({required this.mission});

  final Mission mission;

  Future<void> _set(BuildContext context, String status) async {
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call(
          'updateMissionStatus', {'missionId': mission.id, 'status': status});
      if (context.mounted) showNotice(context, 'Statut mis à jour.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final next = switch (mission.status) {
      'accepted' => ('Je suis en route', 'en_route'),
      'en_route' => ('Intervention commencée', 'in_progress'),
      'in_progress' => ('Marquer comme terminée', 'completed'),
      _ => null,
    };
    if (next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: PrimaryButton(
          label: next.$1, onPressed: () => _set(context, next.$2)),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.missionId});

  final String missionId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final user = context.read<AuthProvider>().user;
    if (user == null || _text.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final missions = context.read<MissionService>();
    final body = _text.text;
    try {
      await missions.sendMessage(
          missionId: widget.missionId, senderId: user.id, text: body);
      _text.clear();
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Conversation')),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder(
              stream: context
                  .read<MissionService>()
                  .watchMessages(widget.missionId),
              builder: (context, snap) {
                final items = snap.data ?? const [];
                if (items.isEmpty) {
                  return const EmptyState(
                    title: 'Aucun message',
                    body:
                        'La conversation s’ouvre après l’acceptation de la mission.',
                    icon: Icons.chat_bubble_outline,
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final message = items[index];
                    final mine = message.senderId == uid;
                    return Align(
                      alignment:
                          mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        constraints: const BoxConstraints(maxWidth: 280),
                        decoration: BoxDecoration(
                          color: mine ? AppColors.night : AppColors.paper,
                          borderRadius: BorderRadius.circular(16),
                          border:
                              mine ? null : Border.all(color: AppColors.line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(message.text,
                                style: TextStyle(
                                    color:
                                        mine ? Colors.white : AppColors.ink)),
                            Text(
                              formatWhen(message.createdAt),
                              style: TextStyle(
                                color: mine
                                    ? const Color(0xFFD5DEE8)
                                    : AppColors.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      decoration:
                          const InputDecoration(hintText: 'Écrire un message'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send_rounded,
                        color: AppColors.emeraldDeep),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class RatingPage extends StatefulWidget {
  const RatingPage({super.key, required this.missionId});

  final String missionId;

  @override
  State<RatingPage> createState() => _RatingPageState();
}

class _RatingPageState extends State<RatingPage> {
  int _stars = 5;
  final _review = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _review.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _loading = true);
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('rateMission', {
        'missionId': widget.missionId,
        'rating': _stars,
        'review': _review.text.trim(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avis')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Comment s’est passée l’intervention ?',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var star = 1; star <= 5; star++)
                IconButton(
                  onPressed: () => setState(() => _stars = star),
                  icon: Icon(
                    star <= _stars
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: AppColors.emeraldDeep,
                  ),
                ),
            ],
          ),
          TextField(
            controller: _review,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Commentaire'),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
              label: 'Envoyer l’avis', loading: _loading, onPressed: _send),
        ],
      ),
    );
  }
}

/// Consentement explicite au partage de position pendant une mission active.
///
/// Par défaut, le suivi s'arrête dès que l'application passe en arrière-plan
/// (voir `BackgroundLocationPause`). Ce réglage ne concerne que la durée d'une
/// mission en cours et se révoque à tout moment.
class _LocationShareCard extends StatelessWidget {
  const _LocationShareCard({required this.mission});

  final Mission mission;

  @override
  Widget build(BuildContext context) {
    final places = context.watch<LocationProvider>();
    final uid = context.read<AuthProvider>().user?.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Partage de position',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'La position n’est jamais transmise quand l’application est fermée, sauf si '
              'vous l’autorisez pendant cette mission. Vous pouvez couper à tout moment.',
              style:
                  TextStyle(color: AppColors.muted, fontSize: 13, height: 1.4),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: places.backgroundConsented,
              title: const Text('Partager pendant la mission',
                  style: TextStyle(fontSize: 14)),
              onChanged: uid == null
                  ? null
                  : (value) async {
                      await places.saveConsent(uid, value);
                      if (!context.mounted) return;
                      showNotice(
                        context,
                        value
                            ? 'Partage activé pour cette mission.'
                            : 'Partage arrêté : la position n’est plus transmise hors application.',
                      );
                    },
            ),
          ],
        ),
      ),
    );
  }
}

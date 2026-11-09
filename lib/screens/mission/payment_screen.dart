import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_config.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../widgets/ui.dart';
import '../setup/payment_guide_screen.dart';

class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key, required this.missionId, required this.kind});

  final String missionId;
  final String kind;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen>
    with WidgetsBindingObserver {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  String _method = 'checkout';
  String? _network;
  bool _loading = false;
  String? _paymentId;
  String? _hint;
  List<Map<String, dynamic>> _networks = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final phone = context.read<AuthProvider>().user?.phone;
    if (phone != null) _phone.text = phone.replaceFirst('+226', '');
    _loadNetworks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _paymentId != null) {
      _verify();
    }
  }

  Future<void> _loadNetworks() async {
    try {
      final data =
          await context.read<FunctionsClient>().call('listPaymentNetworks');
      final raw = data['networks'];
      if (raw is List) {
        setState(() {
          _networks = raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _network =
              _networks.isEmpty ? null : _networks.first['code'] as String?;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _hint = '$e');
    }
  }

  Future<void> _pay() async {
    setState(() => _loading = true);
    try {
      final data = await context.read<FunctionsClient>().call('createPayment', {
        'type': widget.kind,
        'missionId': widget.missionId,
        'method': _method,
        'network': _network,
        'phone': normalizeBfPhone(_phone.text),
        'otp': _otp.text.trim(),
      });
      _paymentId = data['paymentId'] as String? ?? data['id'] as String?;
      final url = data['checkoutUrl'] as String? ?? '';
      final instructions = data['instructions'] as String? ?? '';
      if (url.isNotEmpty) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        if (mounted) {
          setState(() =>
              _hint = 'Confirmez sur la page SasPay, puis revenez vérifier.');
        }
      } else {
        setState(() {
          _hint = instructions.isEmpty
              ? 'Une demande a été envoyée sur votre téléphone. Validez-la, puis vérifiez le statut.'
              : instructions;
        });
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify() async {
    final id = _paymentId;
    if (id == null) {
      showAppSnack(context, 'Lancez d’abord un paiement.', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      final data = await context.read<FunctionsClient>().call('verifyPayment', {
        'paymentId': id,
      });
      final status = (data['status'] as String? ?? '').toUpperCase();
      if (!mounted) return;
      if (status == 'SUCCESS' || data['paid'] == true) {
        showAppSnack(context, 'Paiement confirmé par SasPay.');
        Navigator.pop(context);
      } else {
        showAppSnack(context,
            'Pas encore confirmé ($status). Réessayez dans un instant.');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cash() async {
    setState(() => _loading = true);
    try {
      await context.read<FunctionsClient>().call('declareCashPayment', {
        'missionId': widget.missionId,
      });
      if (mounted) {
        showAppSnack(context,
            'Paiement en espèces enregistré. La commission reste due.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _networks.cast<Map<String, dynamic>?>().firstWhere(
          (n) => n?['code'] == _network,
          orElse: () => null,
        );
    final otpRequired = selected?['otpRequired'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Paiement'),
        actions: [
          IconButton(
            tooltip: 'Comment SasPay est branché',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PaymentGuideScreen()),
            ),
            icon: const Icon(Icons.help_outline),
          ),
        ],
      ),
      body: StreamBuilder(
        stream: context.read<MissionService>().watchOne(widget.missionId),
        builder: (context, snap) {
          final mission = snap.data;
          if (mission == null) {
            return const Center(
                child: CircularProgressIndicator(color: AppColors.forest));
          }
          final amount = widget.kind == 'commission'
              ? (mission.commissionAmount == 0
                  ? commissionOf(
                      mission.billablePrice, AppConfig.commissionRate)
                  : mission.commissionAmount)
              : mission.billablePrice;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              const Text('Mobile Money',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                widget.kind == 'commission'
                    ? 'Commission Go Dépanne sur cette intervention.'
                    : 'Règlement de l’intervention. La plateforme retient sa commission, le reste est reversé au dépanneur.',
                style: const TextStyle(color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              GdCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(serviceLabel(mission),
                        style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 4),
                    PriceText(amount, size: 30),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'checkout', label: Text('Page SasPay')),
                  ButtonSegment(
                      value: 'softpay', label: Text('Sur mon numéro')),
                ],
                selected: {_method},
                onSelectionChanged: (v) => setState(() => _method = v.first),
              ),
              if (_method == 'softpay') ...[
                const SizedBox(height: 12),
                if (_networks.isEmpty)
                  const Text(
                      'Réseaux indisponibles. Utilisez la page SasPay, ou réessayez.')
                else
                  DropdownButtonFormField<String>(
                    initialValue: _network,
                    decoration: const InputDecoration(labelText: 'Réseau'),
                    items: [
                      for (final network in _networks)
                        DropdownMenuItem(
                          value: network['code'] as String?,
                          child: Text('${network['name']}'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _network = v),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'Numéro à débiter', prefixText: '+226 '),
                ),
                if (otpRequired) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _otp,
                    decoration:
                        const InputDecoration(labelText: 'Code OTP Orange'),
                  ),
                  if ((selected?['otpInstructions'] as String?)?.isNotEmpty ==
                      true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        selected!['otpInstructions'] as String,
                        style: const TextStyle(
                            color: AppColors.muted, height: 1.35),
                      ),
                    ),
                ],
              ],
              if (_hint != null) ...[
                const SizedBox(height: 12),
                Text(_hint!, style: const TextStyle(height: 1.35)),
              ],
              const SizedBox(height: 16),
              GdButton(
                label: _method == 'checkout'
                    ? 'Payer avec SasPay'
                    : 'Envoyer la demande',
                loading: _loading,
                onPressed: _pay,
              ),
              const SizedBox(height: 8),
              GdButton(
                label: 'Vérifier le paiement',
                secondary: true,
                onPressed: _loading ? null : _verify,
              ),
              if (widget.kind == 'mission_full') ...[
                const SizedBox(height: 18),
                const Text(
                  'Paiement hors application',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Pour une intervention physique, Google Play autorise le règlement direct. Si le client paie en espèces, la commission reste due par le dépanneur.',
                  style: TextStyle(color: AppColors.muted, height: 1.35),
                ),
                const SizedBox(height: 10),
                GdButton(
                  label: 'Le client a payé en espèces',
                  secondary: true,
                  onPressed: _loading ? null : _cash,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  String serviceLabel(Mission mission) => mission.description;
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../shared/widgets/kit.dart';

class PaymentPage extends StatefulWidget {
  const PaymentPage({super.key, required this.missionId, required this.kind});

  final String missionId;
  final String kind;

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> with WidgetsBindingObserver {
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
      _verify(silent: true);
    }
  }

  Future<void> _loadNetworks() async {
    final functions = context.read<FunctionsClient>();
    try {
      final data = await functions.call('listPaymentNetworks');
      final raw = data['networks'];
      if (!mounted || raw is! List) return;
      setState(() {
        _networks = raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
        _network = _networks.isEmpty ? null : _networks.first['code'] as String?;
      });
    } catch (e) {
      if (mounted) setState(() => _hint = '$e');
    }
  }

  Future<void> _pay() async {
    if (!isBfPhone(_phone.text)) {
      showNotice(context, 'Indiquez le numéro Mobile Money.', error: true);
      return;
    }
    setState(() => _loading = true);
    final functions = context.read<FunctionsClient>();
    try {
      final data = await functions.call('createPayment', {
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
      }
      if (!mounted) return;
      setState(() {
        _hint = url.isNotEmpty
            ? 'La page SasPay est ouverte. Revenir ici ne confirme pas le paiement. Vérifiez le statut.'
            : (instructions.isEmpty
                ? 'Une demande a été envoyée. Validez-la, puis vérifiez le statut.'
                : instructions);
      });
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify({bool silent = false}) async {
    final id = _paymentId;
    if (id == null) {
      if (!silent) showNotice(context, 'Lancez d’abord un paiement.', error: true);
      return;
    }
    setState(() => _loading = true);
    final functions = context.read<FunctionsClient>();
    try {
      final data = await functions.call('verifyPayment', {'paymentId': id});
      final status = (data['status'] as String? ?? '').toUpperCase();
      if (!mounted) return;
      if (status == 'SUCCESS' || data['paid'] == true) {
        showNotice(context, 'Paiement confirmé par le serveur.');
        Navigator.pop(context);
      } else if (!silent) {
        showNotice(context, 'Pas encore confirmé${status.isEmpty ? '' : ' ($status)'} .');
      }
    } catch (e) {
      if (mounted && !silent) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cash() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Espèces reçues ?'),
        content: const Text('Cette action enregistre un paiement en espèces. Elle ne simule pas un paiement SasPay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Non')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _loading = true);
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('declareCashPayment', {'missionId': widget.missionId});
      if (!mounted) return;
      showNotice(context, 'Espèces enregistrées. La commission reste due.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _networks.cast<Map<String, dynamic>?>().where((item) => item?['code'] == _network);
    final otpRequired = selected.isNotEmpty && selected.first?['otpRequired'] == true;
    final isCommission = widget.kind == 'commission';
    return Scaffold(
      appBar: AppBar(title: Text(isCommission ? 'Commission' : 'Paiement')),
      body: StreamBuilder(
        stream: context.read<MissionService>().watchOne(widget.missionId),
        builder: (context, snap) {
          final mission = snap.data;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              const SoftCard(
                child: Text(
                  'Un retour dans l’application ne prouve pas le paiement. Seule la vérification du serveur, après SasPay, peut le confirmer.',
                  style: TextStyle(height: 1.4),
                ),
              ),
              const SizedBox(height: 12),
              if (mission != null) PriceLabel(isCommission ? mission.commissionAmount : mission.billablePrice, size: 30),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'checkout', label: Text('Page SasPay')),
                  ButtonSegment(value: 'softpay', label: Text('Téléphone')),
                ],
                selected: {_method},
                onSelectionChanged: (value) => setState(() => _method = value.first),
              ),
              const SizedBox(height: 12),
              if (_networks.isEmpty)
                const Text('Réseaux indisponibles pour le moment. Réessayez, ou utilisez les espèces si le technicien est sur place.',
                    style: TextStyle(color: AppColors.muted, height: 1.35))
              else
                DropdownButtonFormField<String>(
                  initialValue: _network,
                  decoration: const InputDecoration(labelText: 'Réseau'),
                  items: [
                    for (final network in _networks)
                      if (network['code'] is String)
                        DropdownMenuItem(
                          value: network['code'] as String,
                          child: Text(network['name'] as String? ?? network['code'] as String),
                        ),
                  ],
                  onChanged: (value) => setState(() => _network = value),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Numéro Mobile Money', prefixText: '+226 '),
              ),
              if (otpRequired) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _otp,
                  decoration: InputDecoration(
                    labelText: 'Code OTP',
                    helperText: selected.first?['otpInstructions'] as String?,
                  ),
                ),
              ],
              if ((_hint ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_hint!, style: const TextStyle(height: 1.35)),
              ],
              const SizedBox(height: 16),
              PrimaryButton(
                label: _method == 'checkout' ? 'Ouvrir SasPay' : 'Demander le paiement',
                loading: _loading,
                onPressed: _pay,
              ),
              const SizedBox(height: 8),
              PrimaryButton(
                label: 'Vérifier le statut',
                secondary: true,
                onPressed: _loading ? null : () => _verify(),
              ),
              if (isCommission) ...[
                const SizedBox(height: 8),
                PrimaryButton(label: 'Le client a payé en espèces', secondary: true, onPressed: _loading ? null : _cash),
              ],
            ],
          );
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/formatters.dart';
import '../../core/money.dart';
import '../../models/mission.dart';
import '../../models/monetization_settings.dart';
import '../../models/technician_profile.dart';
import '../../providers/auth_provider.dart';
import '../../services/functions_client.dart';
import '../../services/mission_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';

class PaymentPage extends StatefulWidget {
  const PaymentPage({
    super.key,
    required this.kind,
    this.missionId,
    this.initialAmount,
  });

  /// `'mission'` | `'commission_settlement'` | `'subscription'` | `'boost'`
  final String kind;
  final String? missionId;
  final int? initialAmount;

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> with WidgetsBindingObserver {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _customAmount = TextEditingController();
  String _channel = 'checkout';
  String? _network;
  bool _loading = false;
  bool _requiresOtp = false;
  String? _paymentId;
  String? _hint;
  List<Map<String, dynamic>> _networks = const [];
  String _idempotencyKey = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _idempotencyKey =
        'mob_${DateTime.now().millisecondsSinceEpoch}_${widget.kind}';
    final phone = context.read<AuthProvider>().user?.phone;
    if (phone != null) _phone.text = phone.replaceFirst('+226', '');
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      _customAmount.text = '${widget.initialAmount}';
    }
    _loadNetworks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phone.dispose();
    _otp.dispose();
    _customAmount.dispose();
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
        _networks = raw
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _network =
            _networks.isEmpty ? null : _networks.first['code'] as String?;
      });
    } catch (e) {
      if (mounted) setState(() => _hint = '$e');
    }
  }

  String _normalizedKind() {
    if (widget.kind == 'mission_full') return 'mission';
    if (widget.kind == 'commission') return 'commission_settlement';
    return widget.kind;
  }

  Future<void> _pay({int? maxSettlementAmount}) async {
    if (_channel == 'softpay' && !isBfPhone(_phone.text)) {
      showNotice(context, 'Indiquez un numéro Mobile Money burkinabè valide.',
          error: true);
      return;
    }
    final kind = _normalizedKind();
    int? settlementAmount;
    if (kind == 'commission_settlement') {
      final parsed =
          int.tryParse(_customAmount.text.replaceAll(RegExp(r'\D'), ''));
      final fallback = maxSettlementAmount ?? 0;
      settlementAmount = parsed ?? fallback;
      if (settlementAmount < AppConfig.minPayment) {
        showNotice(
            context, 'Montant minimum : ${formatFcfa(AppConfig.minPayment)}.',
            error: true);
        return;
      }
      if (maxSettlementAmount != null &&
          settlementAmount > maxSettlementAmount) {
        settlementAmount = maxSettlementAmount;
      }
    }

    setState(() => _loading = true);
    final functions = context.read<FunctionsClient>();
    try {
      final data = await functions.call('createPayment', {
        'kind': kind,
        'channel': _channel,
        if (widget.missionId != null) 'missionId': widget.missionId,
        if (settlementAmount != null) 'amount': settlementAmount,
        if (_network != null) 'network': _network,
        if (_phone.text.trim().isNotEmpty)
          'phone': normalizeBfPhone(_phone.text),
        if (_otp.text.trim().isNotEmpty) 'otp': _otp.text.trim(),
        'idempotencyKey': _idempotencyKey,
        'source': 'mobile',
      });
      _paymentId = data['paymentId'] as String? ?? data['id'] as String?;
      _requiresOtp = data['requiresOtp'] == true;
      final url = data['checkoutUrl'] as String? ?? '';
      final instructions = data['instructions'] as String? ?? '';
      if (url.isNotEmpty) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
      if (!mounted) return;
      setState(() {
        _hint = url.isNotEmpty
            ? 'La page SasPay est ouverte. Revenir ici ne valide pas le paiement : appuyez sur « Vérifier le statut ».'
            : (instructions.isNotEmpty
                ? instructions
                : 'Demande envoyée. Validez sur votre téléphone puis vérifiez le statut.');
      });
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmOtp() async {
    final id = _paymentId;
    if (id == null || _otp.text.trim().length < 4) {
      showNotice(context, 'Saisissez le code OTP reçu.', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      final res =
          await context.read<FunctionsClient>().call('confirmPaymentOtp', {
        'paymentId': id,
        'otp': _otp.text.trim(),
      });
      if (!mounted) return;
      if (res['paid'] == true ||
          (res['status'] as String? ?? '').toUpperCase() == 'SUCCESS') {
        showNotice(context, 'Paiement confirmé par le serveur.');
        Navigator.pop(context);
      } else {
        showNotice(
            context, 'OTP envoyé. Vérifiez le statut dans quelques instants.');
      }
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify({bool silent = false}) async {
    final id = _paymentId;
    if (id == null) {
      if (!silent)
        showNotice(context, 'Lancez d’abord un paiement.', error: true);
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
        showNotice(context,
            'Pas encore confirmé${status.isEmpty ? '' : ' ($status)'}.');
      }
    } catch (e) {
      if (mounted && !silent) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cash() async {
    if (widget.missionId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmer le paiement en espèces ?'),
        content: const Text(
          'Cette action enregistre un règlement en espèces sur place. La commission due sera ajoutée au compte du dépanneur.',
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
    if (ok != true || !mounted) return;
    setState(() => _loading = true);
    try {
      await context.read<FunctionsClient>().call('declareCashPayment', {
        'missionId': widget.missionId,
      });
      if (!mounted) return;
      showNotice(context, 'Paiement en espèces enregistré.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = context.watch<AuthProvider>().user?.id ?? '';
    final kind = _normalizedKind();
    final isMission = kind == 'mission';
    final isCommission = kind == 'commission_settlement';
    final selected = _networks
        .cast<Map<String, dynamic>?>()
        .where((item) => item?['code'] == _network);
    final otpRequired = _requiresOtp ||
        (selected.isNotEmpty && selected.first?['otpRequired'] == true);

    final title = switch (kind) {
      'commission_settlement' => 'Régler la commission',
      'subscription' => 'Pack Premium',
      'boost' => 'Mise en avant',
      _ => 'Paiement de l’intervention',
    };

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: StreamBuilder<MonetizationSettings>(
        stream: context.read<TechnicianService>().watchSettings(),
        initialData: const MonetizationSettings(),
        builder: (context, settingsSnap) {
          final settings = settingsSnap.data ?? const MonetizationSettings();
          return StreamBuilder<TechnicianProfile?>(
            stream: isCommission
                ? context.read<TechnicianService>().watch(uid)
                : const Stream<TechnicianProfile?>.empty(),
            builder: (context, techSnap) {
              final tech = techSnap.data;
              return StreamBuilder<Mission?>(
                stream: widget.missionId != null
                    ? context.read<MissionService>().watchOne(widget.missionId!)
                    : const Stream<Mission?>.empty(),
                builder: (context, missionSnap) {
                  final mission = missionSnap.data;
                  final due = tech?.commissionDue ?? 0;
                  if (isCommission && _customAmount.text.isEmpty && due > 0) {
                    _customAmount.text = '$due';
                  }

                  final displayAmount = isMission
                      ? (mission?.billablePrice ?? 0)
                      : isCommission
                          ? due
                          : (kind == 'subscription'
                              ? settings.premiumPrice
                              : settings.boostPrice);

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    children: [
                      const SoftCard(
                        child: Text(
                          'Seule la vérification serveur (après paiement SasPay) confirme votre règlement et met à jour votre solde.',
                          style: TextStyle(height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (displayAmount > 0) ...[
                        Text(
                          isCommission
                              ? 'Solde de commission due'
                              : 'Montant à régler',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                        PriceLabel(displayAmount, size: 30),
                      ],
                      if (isCommission &&
                          settings.allowPartialCommissionSettlement &&
                          due > AppConfig.minPayment) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _customAmount,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Montant à payer (F CFA)',
                            helperText:
                                'Minimum ${formatFcfa(AppConfig.minPayment)} · Maximum ${formatFcfa(due)}',
                            suffixIcon: TextButton(
                              onPressed: () =>
                                  setState(() => _customAmount.text = '$due'),
                              child: const Text('Tout'),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                              value: 'checkout', label: Text('Page SasPay')),
                          ButtonSegment(
                              value: 'softpay',
                              label: Text('Mobile Money direct')),
                        ],
                        selected: {_channel},
                        onSelectionChanged: (value) =>
                            setState(() => _channel = value.first),
                      ),
                      const SizedBox(height: 12),
                      if (_channel == 'softpay') ...[
                        if (_networks.isEmpty)
                          const Text(
                            'Réseaux Mobile Money indisponibles pour le moment.',
                            style:
                                TextStyle(color: AppColors.muted, height: 1.35),
                          )
                        else
                          DropdownButtonFormField<String>(
                            initialValue: _network,
                            decoration: const InputDecoration(
                                labelText: 'Réseau Mobile Money'),
                            items: [
                              for (final network in _networks)
                                if (network['code'] is String)
                                  DropdownMenuItem(
                                    value: network['code'] as String,
                                    child: Text(network['name'] as String? ??
                                        network['code'] as String),
                                  ),
                            ],
                            onChanged: (value) =>
                                setState(() => _network = value),
                          ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: _channel == 'softpay'
                              ? 'Numéro Mobile Money'
                              : 'Numéro de contact (facultatif)',
                          prefixText: '+226 ',
                        ),
                      ),
                      if (otpRequired) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _otp,
                          decoration: InputDecoration(
                            labelText: 'Code OTP USSD',
                            helperText: selected.isEmpty
                                ? null
                                : selected.first?['otpInstructions'] as String?,
                          ),
                        ),
                        if (_paymentId != null) ...[
                          const SizedBox(height: 8),
                          PrimaryButton(
                            label: 'Confirmer le code OTP',
                            secondary: true,
                            loading: _loading,
                            onPressed: _confirmOtp,
                          ),
                        ],
                      ],
                      if ((_hint ?? '').isNotEmpty) ...[
                        const SizedBox(height: 12),
                        SoftCard(
                            child: Text(_hint!,
                                style: const TextStyle(height: 1.4))),
                      ],
                      const SizedBox(height: 16),
                      PrimaryButton(
                        label: _channel == 'checkout'
                            ? 'Ouvrir SasPay'
                            : 'Lancer le paiement',
                        loading: _loading,
                        onPressed: (isCommission && due < AppConfig.minPayment)
                            ? null
                            : () => _pay(
                                maxSettlementAmount: isCommission ? due : null),
                      ),
                      const SizedBox(height: 8),
                      PrimaryButton(
                        label: 'Vérifier le statut',
                        secondary: true,
                        onPressed: _loading ? null : () => _verify(),
                      ),
                      if (isMission && widget.missionId != null) ...[
                        const SizedBox(height: 8),
                        PrimaryButton(
                          label: 'Déclarer un paiement en espèces',
                          secondary: true,
                          onPressed: _loading ? null : _cash,
                        ),
                      ],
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

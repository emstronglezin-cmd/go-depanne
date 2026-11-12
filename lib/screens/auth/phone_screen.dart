import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/firebase_gate.dart';
import '../../core/theme.dart';
import '../../services/auth_service.dart';
import '../../widgets/ui.dart';

class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key});

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _verificationId;
  bool _loading = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _loading = true);
    await context.read<AuthService>().verifyPhone(
          phone: _phone.text,
          onCodeSent: (id) {
            if (!mounted) return;
            setState(() {
              _verificationId = id;
              _loading = false;
            });
          },
          onError: (error) {
            if (!mounted) return;
            setState(() => _loading = false);
            showAppSnack(context, error.message, error: true);
          },
          onAutoVerified: (credential) async {
            await _sign(credential);
          },
        );
  }

  Future<void> _confirm() async {
    final id = _verificationId;
    if (id == null) return;
    setState(() => _loading = true);
    try {
      final credential =
          context.read<AuthService>().credentialFromCode(id, _code.text);
      await _sign(credential);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sign(PhoneAuthCredential credential) async {
    await context.read<AuthService>().signInWithCredential(credential);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final sent = _verificationId != null;
    return Scaffold(
      backgroundColor: AppColors.forestDeep,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 24, 18),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Téléphone',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: AppColors.sand,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
                children: [
                  const Text(
                    'Un code SMS, puis c’est ouvert.',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.15),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    FirebaseGate.ready
                        ? 'Le code est envoyé par Firebase sur votre numéro burkinabè.'
                        : 'La vérification SMS s’active avec Firebase. En attendant, créez un compte avec votre e-mail.',
                    style: const TextStyle(color: AppColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 22),
                  if (FirebaseGate.ready) ...[
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      enabled: !sent,
                      decoration: const InputDecoration(
                        labelText: 'Numéro',
                        prefixIcon: Icon(Icons.phone_outlined),
                        prefixText: '+226 ',
                        hintText: '70 12 34 56',
                      ),
                    ),
                    if (sent) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _code,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Code reçu par SMS',
                          prefixIcon: Icon(Icons.sms_outlined),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    GdButton(
                      label: sent ? 'Valider le code' : 'Recevoir le code',
                      loading: _loading,
                      onPressed: sent ? _confirm : _send,
                    ),
                  ] else
                    GdButton(
                      label: 'Retour',
                      secondary: true,
                      onPressed: () => Navigator.pop(context),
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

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
  String? _hint;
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
              _hint = context.read<AuthService>().localSmsHint;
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
      if (!FirebaseGate.ready) {
        await context.read<AuthService>().confirmPhoneCode(id, _code.text);
        if (mounted) Navigator.pop(context);
        return;
      }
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
      appBar: AppBar(title: const Text('Téléphone')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          const Text(
            'Un code SMS, puis c’est ouvert.',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w700, height: 1.15),
          ),
          const SizedBox(height: 8),
          const Text(
            'Orange Money et Moov utilisent le même numéro. Ici, il sert seulement à vous identifier.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            enabled: !sent,
            decoration: const InputDecoration(
              labelText: 'Numéro',
              prefixText: '+226 ',
              hintText: '70 12 34 56',
            ),
          ),
          if (sent) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Code reçu par SMS'),
            ),
            if (_hint != null) ...[
              const SizedBox(height: 8),
              Text(_hint!, style: const TextStyle(height: 1.35)),
            ],
          ],
          const SizedBox(height: 18),
          GdButton(
            label: sent ? 'Valider le code' : 'Recevoir le code',
            loading: _loading,
            onPressed: sent ? _confirm : _send,
          ),
        ],
      ),
    );
  }
}

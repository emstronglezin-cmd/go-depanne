import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_exception.dart';

/// Erreur levée quand la session administrateur n'a pas franchi la double
/// authentification (niveau `aal2`). L'interface propose alors l'enrôlement.
class MfaRequiredException extends AppException {
  MfaRequiredException()
      : super('Double authentification requise pour cette action.');
}

/// Niveau d'assurance réel de la session courante.
///
/// `aal2` signifie qu'un facteur vérifié (TOTP) a été utilisé. Un simple mot de
/// passe donne `aal1`.
String sessionAssuranceLevel() {
  final token = Supabase.instance.client.auth.currentSession?.accessToken;
  if (token == null) return 'aal1';
  try {
    final part = token.split('.')[1];
    final padded = part.padRight((part.length / 4).ceil() * 4, '=');
    final payload = String.fromCharCodes(
      Uri.parse(
              'data:application/json;base64,${padded.replaceAll('-', '+').replaceAll('_', '/')}')
          .data!
          .contentAsBytes(),
    );
    final claims =
        payload.isEmpty ? const <String, dynamic>{} : _decode(payload);
    final level = claims['aal'];
    return level is String && level.isNotEmpty ? level : 'aal1';
  } catch (_) {
    return 'aal1';
  }
}

Map<String, dynamic> _decode(String json) {
  // Décodage minimal : les JWT contiennent uniquement des chaînes.
  final match = RegExp(r'"aal"\s*:\s*"([^"]+)"').firstMatch(json);
  return {'aal': match?.group(1)};
}

/// Vérifie que la session est au niveau `aal2`. Utilisé avant toute action
/// d'administration : le serveur refuse de son côté, l'interface explique.
bool sessionIsMfaVerified() => sessionAssuranceLevel() == 'aal2';

/// Enrôlement TOTP, affiché à l'administrateur qui n'a pas encore activé la
/// double authentification. Aucune action n'est possible avant validation.
Future<bool> ensureAdminMfa(BuildContext context) async {
  if (sessionIsMfaVerified()) return true;
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => const MfaEnrollmentPage()),
  );
  return ok == true;
}

class MfaEnrollmentPage extends StatefulWidget {
  const MfaEnrollmentPage({super.key});
  @override
  State<MfaEnrollmentPage> createState() => _MfaEnrollmentPageState();
}

class _MfaEnrollmentPageState extends State<MfaEnrollmentPage> {
  String? _secret;
  String? _factorId;
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _enroll();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _enroll() async {
    setState(() => _busy = true);
    try {
      final auth = Supabase.instance.client.auth;
      final factors = await auth.mfa.listFactors();
      for (final factor in factors.all) {
        if (factor.factorType == FactorType.totp) {
          await auth.mfa.unenroll(factor.id);
        }
      }
      final response = await auth.mfa.enroll();
      if (!mounted) return;
      setState(() {
        _secret = response.totp?.secret;
        _factorId = response.id;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final id = _factorId;
    if (id == null || _code.text.trim().length < 6) {
      setState(() => _error = 'Saisissez le code à 6 chiffres.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.mfa.challengeAndVerify(
        factorId: id,
        code: _code.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Code refusé. Réessayez.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Double authentification')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Les actions d’administration exigent un code de vérification en plus du mot de passe. '
            'Ajoutez la clé ci-dessous dans votre application d’authentification (Google Authenticator, Authy, 1Password).',
          ),
          const SizedBox(height: 16),
          if (_busy && _secret == null) const CircularProgressIndicator(),
          if (_secret != null) ...[
            SelectableText(
              _secret!,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: 'Code à 6 chiffres',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _verify,
              child: const Text('Activer la double authentification'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
    );
  }
}

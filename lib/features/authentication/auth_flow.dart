import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../shared/widgets/kit.dart';
import '../settings/legal_page.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade =
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return Scaffold(
      backgroundColor: AppColors.night,
      body: SafeArea(
        child: FadeTransition(
          opacity: fade,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Mark(),
                const Spacer(),
                const Text(
                  'Go Dépanne',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 40,
                      fontWeight: FontWeight.w700,
                      height: 1),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Un professionnel vérifié, près de chez vous, au Burkina Faso.',
                  style: TextStyle(
                      color: Color(0xFFD5DEE8), fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 28),
                PrimaryButton(
                  label: 'Créer un compte',
                  onPressed: () => _open(const RegisterPage()),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: 'J’ai déjà un compte',
                  secondary: true,
                  onPressed: () => _open(const LoginPage()),
                ),
                Center(
                  child: TextButton(
                    onPressed: () => _open(const LegalPage()),
                    child: const Text('Confidentialité et conditions',
                        style: TextStyle(color: Color(0xFFD5DEE8))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }
}

class _Mark extends StatelessWidget {
  const _Mark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: AppColors.emerald,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Icon(Icons.bolt_rounded, color: AppColors.night, size: 32),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _loading = true);
    final auth = context.read<AuthService>();
    try {
      await auth.signInEmail(_email.text, _password.text);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connexion')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text('Revenez avec le même compte.',
                style: TextStyle(color: AppColors.muted, height: 1.4)),
            const SizedBox(height: 18),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'E-mail'),
              validator: (value) {
                final email = (value ?? '').trim();
                if (!email.contains('@') || !email.contains('.'))
                  return 'Adresse e-mail invalide.';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
              validator: (value) =>
                  (value ?? '').isEmpty ? 'Mot de passe requis' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const ForgotPage())),
                child: const Text('Mot de passe oublié'),
              ),
            ),
            PrimaryButton(
                label: 'Se connecter', loading: _loading, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  String _role = 'client';
  String _city = burkinaCities.first;
  final Set<String> _services = {'electricite'};
  int _price = 5000;
  bool _acceptedCgu = false;
  bool _loading = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!isBfPhone(_phone.text)) {
      showNotice(context, 'Numéro burkinabè invalide. Exemple : 70 12 34 56.',
          error: true);
      return;
    }
    if (!_acceptedCgu) {
      showNotice(
          context, 'Veuillez lire et accepter les conditions d’utilisation.',
          error: true);
      return;
    }
    setState(() => _loading = true);
    final auth = context.read<AuthService>();
    try {
      await auth.registerEmail(
        name: _name.text,
        email: _email.text,
        password: _password.text,
        phone: _phone.text,
        role: _role,
        city: _city,
        services: _services.toList(),
        indicativePrice: _price,
        bio: _bio.text,
        cguVersion: AppConfig.cguVersion,
      );
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Inscription')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'client', label: Text('Client')),
                ButtonSegment(value: 'technician', label: Text('Technicien')),
              ],
              selected: {_role},
              onSelectionChanged: (value) =>
                  setState(() => _role = value.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom'),
              validator: (value) => (value ?? '').trim().length < 2
                  ? 'Indiquez votre nom.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail'),
              validator: (value) {
                final email = (value ?? '').trim();
                if (!email.contains('@') || !email.contains('.'))
                  return 'Adresse e-mail invalide.';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Téléphone', prefixText: '+226 '),
              validator: (value) =>
                  isBfPhone(value ?? '') ? null : 'Numéro burkinabè invalide.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _city,
              decoration: const InputDecoration(labelText: 'Ville'),
              items: [
                for (final city in burkinaCities)
                  DropdownMenuItem(value: city, child: Text(city))
              ],
              onChanged: (value) {
                if (value != null) setState(() => _city = value);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
              validator: (value) =>
                  (value ?? '').length < 8 ? '8 caractères minimum.' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _confirm,
              obscureText: true,
              decoration:
                  const InputDecoration(labelText: 'Confirmer le mot de passe'),
              validator: (value) => value == _password.text
                  ? null
                  : 'Les mots de passe ne correspondent pas.',
            ),
            if (_role == 'technician') ...[
              const SizedBox(height: 18),
              const Text('Métiers',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final service in serviceCatalog)
                    FilterChip(
                      label: Text(service.label),
                      selected: _services.contains(service.id),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _services.add(service.id);
                          } else if (_services.length > 1) {
                            _services.remove(service.id);
                          }
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _bio,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Présentation'),
              ),
              const SizedBox(height: 8),
              Text('Prix indicatif : $_price F CFA'),
              Slider(
                value: _price.toDouble(),
                min: 1000,
                max: 50000,
                divisions: 49,
                label: '$_price',
                onChanged: (value) => setState(() => _price = value.round()),
              ),
            ],
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _acceptedCgu,
              onChanged: (v) => setState(() => _acceptedCgu = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('J’accepte les '),
                  GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LegalPage()),
                    ),
                    child: const Text(
                      'CGU et la confidentialité',
                      style: TextStyle(
                        color: AppColors.emeraldDeep,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            PrimaryButton(
                label: 'Créer mon compte',
                loading: _loading,
                onPressed: _submit),
            const SizedBox(height: 8),
            const Text(
              'Le rôle choisi est enregistré sur votre profil. Un technicien doit soumettre sa pièce d’identité recto/verso et être validé par un administrateur avant de passer en ligne.',
              style:
                  TextStyle(color: AppColors.muted, height: 1.35, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class ForgotPage extends StatefulWidget {
  const ForgotPage({super.key});

  @override
  State<ForgotPage> createState() => _ForgotPageState();
}

class _ForgotPageState extends State<ForgotPage> {
  final _email = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _loading = true);
    final auth = context.read<AuthService>();
    try {
      await auth.sendReset(_email.text);
      if (!mounted) return;
      showNotice(context,
          'Si ce compte existe, un e-mail de réinitialisation a été demandé.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showNotice(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mot de passe oublié')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text(
            'Saisissez l’e-mail du compte. L’envoi dépend de la messagerie configurée sur le serveur.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'E-mail'),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
              label: 'Envoyer le lien', loading: _loading, onPressed: _send),
        ],
      ),
    );
  }
}

class CompleteProfilePage extends StatefulWidget {
  const CompleteProfilePage({super.key});

  @override
  State<CompleteProfilePage> createState() => _CompleteProfilePageState();
}

class _CompleteProfilePageState extends State<CompleteProfilePage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String _role = 'client';
  String _city = burkinaCities.first;
  bool _acceptedCgu = false;
  bool _loading = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2 || !isBfPhone(_phone.text)) {
      showNotice(context, 'Nom et téléphone burkinabè requis.', error: true);
      return;
    }
    if (!_acceptedCgu) {
      showNotice(context, 'Veuillez accepter les conditions d’utilisation.',
          error: true);
      return;
    }
    setState(() => _loading = true);
    final auth = context.read<AuthService>();
    try {
      await auth.completeProfile(
        name: _name.text,
        phone: _phone.text,
        role: _role,
        city: _city,
        services: const ['autres'],
        indicativePrice: 5000,
        bio: '',
        cguVersion: AppConfig.cguVersion,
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text('Compléter le profil',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text(
              'Votre session est ouverte, mais le profil n’est pas encore lisible.',
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 18),
            TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nom')),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'Téléphone', prefixText: '+226 '),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _city,
              decoration: const InputDecoration(labelText: 'Ville'),
              items: [
                for (final city in burkinaCities)
                  DropdownMenuItem(value: city, child: Text(city))
              ],
              onChanged: (value) {
                if (value != null) setState(() => _city = value);
              },
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'client', label: Text('Client')),
                ButtonSegment(value: 'technician', label: Text('Technicien')),
              ],
              selected: {_role},
              onSelectionChanged: (value) =>
                  setState(() => _role = value.first),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _acceptedCgu,
              onChanged: (v) => setState(() => _acceptedCgu = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Wrap(
                children: [
                  const Text('J’accepte les '),
                  GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LegalPage()),
                    ),
                    child: const Text(
                      'CGU Go Dépanne',
                      style: TextStyle(
                        color: AppColors.emeraldDeep,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
                label: 'Enregistrer', loading: _loading, onPressed: _save),
            TextButton(
              onPressed: () => context.read<AuthProvider>().signOut(),
              child: const Text('Se déconnecter'),
            ),
          ],
        ),
      ),
    );
  }
}

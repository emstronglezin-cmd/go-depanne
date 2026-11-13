import 'package:flutter/material.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import '../../services/auth_service.dart';
import '../../widgets/ui.dart';
import 'package:provider/provider.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _bio = TextEditingController();
  String _role = 'client';
  String _city = burkinaCities.first;
  final _services = <String>{'electricite'};
  int _price = 5000;
  bool _loading = false;
  bool _accepted = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!_accepted) {
      showAppSnack(context, 'Acceptez les conditions pour continuer.',
          error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      await context.read<AuthService>().registerEmail(
            name: _name.text,
            email: _email.text,
            password: _password.text,
            phone: _phone.text,
            role: _role,
            city: _city,
            services: _services.toList(),
            indicativePrice: _price,
            bio: _bio.text,
          );
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.sand,
      appBar: AppBar(
        title: const Text('Créer un compte'),
        backgroundColor: AppColors.sand,
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            const Text(
              'Votre compte, vos missions.',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.1),
            ),
            const SizedBox(height: 6),
            const Text(
              'Client ou dépanneur, les informations demandées sont les vôtres.',
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 18),
            const Text(
              'Vous êtes…',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                    child: _RoleCard(
                  selected: _role == 'client',
                  title: 'Client',
                  subtitle: 'Je cherche un dépanneur',
                  icon: Icons.home_repair_service_outlined,
                  onTap: () => setState(() => _role = 'client'),
                )),
                const SizedBox(width: 10),
                Expanded(
                    child: _RoleCard(
                  selected: _role == 'technician',
                  title: 'Dépanneur',
                  subtitle: 'Je propose mes services',
                  icon: Icons.engineering_outlined,
                  onTap: () => setState(() => _role = 'technician'),
                )),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom complet'),
              validator: (v) =>
                  (v ?? '').trim().length >= 3 ? null : 'Indiquez votre nom',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail'),
              validator: (v) =>
                  v != null && v.contains('@') ? null : 'E-mail invalide',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Téléphone',
                hintText: '70 12 34 56',
                prefixText: '+226 ',
              ),
              validator: (v) =>
                  (v ?? '').replaceAll(RegExp(r'\D'), '').length >= 8
                      ? null
                      : 'Numéro burkinabè à 8 chiffres',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mot de passe'),
              validator: (v) =>
                  (v ?? '').length >= 8 ? null : '8 caractères minimum',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _city,
              decoration: const InputDecoration(labelText: 'Ville'),
              items: [
                for (final city in burkinaCities)
                  DropdownMenuItem(value: city, child: Text(city)),
              ],
              onChanged: (v) => setState(() => _city = v ?? _city),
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
                decoration: const InputDecoration(
                  labelText: 'Présentation',
                  hintText: 'Années d’expérience, quartiers couverts…',
                ),
              ),
              const SizedBox(height: 12),
              Text('Prix indicatif : $_price F CFA',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Slider(
                value: _price.toDouble(),
                min: 2000,
                max: 50000,
                divisions: 48,
                label: '$_price',
                onChanged: (v) => setState(() => _price = v.round()),
              ),
            ],
            const SizedBox(height: 8),
            CheckboxListTile(
              value: _accepted,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                'J’accepte les conditions et la politique de confidentialité.',
                style: TextStyle(fontSize: 14),
              ),
              onChanged: (v) => setState(() => _accepted = v ?? false),
            ),
            const SizedBox(height: 8),
            GdButton(
                label: 'Créer mon compte',
                loading: _loading,
                onPressed: _submit),
          ],
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.forest : AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: selected ? AppColors.forest : AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: selected ? Colors.white : AppColors.forest),
              const SizedBox(height: 10),
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.ink)),
              Text(subtitle,
                  style: TextStyle(
                      fontSize: 12,
                      color: selected ? Colors.white70 : AppColors.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

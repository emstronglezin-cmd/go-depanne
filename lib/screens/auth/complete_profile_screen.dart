import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import '../../services/auth_service.dart';
import '../../widgets/ui.dart';

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  String _role = 'client';
  String _city = burkinaCities.first;
  final _services = <String>{'electricite'};
  final int _price = 5000;
  bool _loading = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 3) {
      showAppSnack(context, 'Indiquez votre nom.', error: true);
      return;
    }
    setState(() => _loading = true);
    try {
      await context.read<AuthService>().completeProfile(
            name: _name.text,
            phone: _phone.text,
            role: _role,
            city: _city,
            services: _services.toList(),
            indicativePrice: _price,
            bio: _bio.text,
          );
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Votre profil'),
        actions: [
          TextButton(
            onPressed: () => context.read<AuthService>().signOut(),
            child: const Text('Quitter'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          const Text(
            'Encore deux informations.',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Le téléphone est vérifié. Dites-nous qui vous êtes pour ouvrir le bon espace.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nom complet'),
          ),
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
                DropdownMenuItem(value: city, child: Text(city)),
            ],
            onChanged: (v) => setState(() => _city = v ?? _city),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'client', label: Text('Client')),
              ButtonSegment(value: 'technician', label: Text('Dépanneur')),
            ],
            selected: {_role},
            onSelectionChanged: (v) => setState(() => _role = v.first),
          ),
          if (_role == 'technician') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final service in serviceCatalog)
                  FilterChip(
                    label: Text(service.label),
                    selected: _services.contains(service.id),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _services.add(service.id);
                      } else if (_services.length > 1) {
                        _services.remove(service.id);
                      }
                    }),
                  ),
              ],
            ),
            TextField(
              controller: _bio,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Présentation'),
            ),
          ],
          const SizedBox(height: 18),
          GdButton(label: 'Continuer', loading: _loading, onPressed: _save),
        ],
      ),
    );
  }
}

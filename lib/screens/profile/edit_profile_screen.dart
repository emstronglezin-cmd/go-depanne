import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/app_user.dart';
import '../../services/technician_service.dart';
import '../../widgets/ui.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _bio;
  late String _city;
  late final Set<String> _services;
  late int _price;
  bool _loading = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.user.name);
    _phone = TextEditingController(text: _localDigits(widget.user.phone));
    _bio = TextEditingController();
    _city = burkinaCities.contains(widget.user.city) ? widget.user.city : burkinaCities.first;
    _services = {'electricite'};
    _price = 5000;
    _load();
  }

  String _localDigits(String? raw) {
    final n = normalizeBfPhone(raw ?? '');
    if (!isBfPhone(n)) return '';
    return n.substring(4);
  }

  Future<void> _load() async {
    if (!widget.user.isTechnician) {
      setState(() => _ready = true);
      return;
    }
    final tech = await context.read<TechnicianService>().load(widget.user.id);
    if (!mounted) return;
    if (tech != null) {
      _bio.text = tech.bio;
      _services
        ..clear()
        ..addAll(tech.services.isEmpty ? ['autres'] : tech.services);
      _price = tech.indicativePrice;
      if (burkinaCities.contains(tech.city)) _city = tech.city;
    }
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) {
      showAppSnack(context, 'Indiquez votre nom.', error: true);
      return;
    }
    if (!isBfPhone(_phone.text)) {
      showAppSnack(context, 'Numéro burkinabè invalide.', error: true);
      return;
    }
    setState(() => _loading = true);
    final technicians = context.read<TechnicianService>();
    try {
      final phone = normalizeBfPhone(_phone.text);
      await technicians.updateProfileFields(
            uid: widget.user.id,
            name: name,
            phone: phone,
            city: _city,
            technician: widget.user.isTechnician,
          );
      if (!mounted) return;
      if (widget.user.isTechnician) {
        await technicians.updatePublicProfile(
              uid: widget.user.id,
              name: name,
              bio: _bio.text.trim(),
              services: _services.toList(),
              indicativePrice: _price,
              city: _city,
            );
      }
      if (!mounted) return;
      showAppSnack(context, 'Profil enregistré.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Modifier le profil')),
      body: !_ready
          ? const Center(child: CircularProgressIndicator(color: AppColors.forest))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nom'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone',
                    prefixText: '+226 ',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _city,
                  decoration: const InputDecoration(labelText: 'Ville'),
                  items: [
                    for (final city in burkinaCities)
                      DropdownMenuItem(value: city, child: Text(city)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _city = value);
                  },
                ),
                if (widget.user.isTechnician) ...[
                  const SizedBox(height: 18),
                  const Text('Métiers', style: TextStyle(fontWeight: FontWeight.w700)),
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
                  const SizedBox(height: 12),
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
                const SizedBox(height: 18),
                GdButton(
                  label: 'Enregistrer',
                  loading: _loading,
                  onPressed: _save,
                ),
              ],
            ),
    );
  }
}

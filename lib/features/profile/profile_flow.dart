import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../models/app_user.dart';
import '../../providers/auth_provider.dart';
import '../../services/auth_service.dart';
import '../../services/functions_client.dart';
import '../../services/notification_service.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../settings/legal_page.dart';
import '../verification/documents_page.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const Scaffold(body: LoadingCenter());
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          NightHeader(
            title: user.name,
            subtitle: '${_roleLabel(user.role)} · ${user.city}',
            trailing: PersonAvatar(url: user.photoUrl, name: user.name, radius: 28),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              children: [
                _Action(
                  icon: Icons.edit_outlined,
                  label: 'Modifier le profil',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => EditProfilePage(user: user)),
                  ),
                ),
                _Action(
                  icon: Icons.photo_camera_outlined,
                  label: 'Photo de profil',
                  onTap: () => _changePhoto(context, user),
                ),
                if (user.isTechnician)
                  _Action(
                    icon: Icons.badge_outlined,
                    label: 'Vérification d’identité (KYC)',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const DocumentsPage()),
                    ),
                  ),
                if (!user.isAdmin)
                  FutureBuilder<Map<String, dynamic>>(
                    future: context.read<FunctionsClient>().call('canClaimAdmin'),
                    builder: (context, snap) {
                      if (snap.data?['eligible'] != true) return const SizedBox.shrink();
                      return _Action(
                        icon: Icons.admin_panel_settings_outlined,
                        label: 'Activer mon accès administrateur',
                        onTap: () => _claimAdmin(context),
                      );
                    },
                  ),
                _Action(
                  icon: Icons.policy_outlined,
                  label: 'Confidentialité et conditions',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalPage()),
                  ),
                ),
                _Action(
                  icon: Icons.logout_rounded,
                  label: 'Se déconnecter',
                  onTap: () => _signOut(context),
                ),
                _Action(
                  icon: Icons.delete_outline,
                  label: 'Supprimer le compte',
                  onTap: () => _delete(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _roleLabel(String role) {
    return switch (role) {
      'technician' => 'Technicien',
      'admin' => 'Administration',
      _ => 'Client',
    };
  }

  Future<void> _claimAdmin(BuildContext context) async {
    try {
      await context.read<FunctionsClient>().call('claimAdmin');
      if (context.mounted) showNotice(context, 'Rôle administrateur activé.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _signOut(BuildContext context) async {
    try {
      await context.read<AuthProvider>().signOut();
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _changePhoto(BuildContext context, AppUser user) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(context, 1),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: const Text('Retirer la photo'),
              onTap: () => Navigator.pop(context, -1),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice < 0) {
      final remove = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Retirer la photo ?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Non')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Retirer')),
          ],
        ),
      );
      if (remove == true && context.mounted) {
        final auth = context.read<AuthService>();
        final technicians = context.read<TechnicianService>();
        try {
          await auth.updatePhoto(user.id, '');
          if (user.isTechnician) await technicians.setPhoto(user.id, '');
          if (context.mounted) showNotice(context, 'Photo retirée.');
        } catch (e) {
          if (context.mounted) showNotice(context, '$e', error: true);
        }
      }
      return;
    }
    final storage = context.read<StorageService>();
    try {
      final file = await storage.pickImage(camera: choice == 1);
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Utiliser cette photo ?'),
          content: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, height: 220, fit: BoxFit.cover),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmer')),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      final auth = context.read<AuthService>();
      final technicians = context.read<TechnicianService>();
      final url = await storage.uploadAvatar(user.id, file);
      if (!context.mounted) return;
      await auth.updatePhoto(user.id, url);
      if (user.isTechnician && context.mounted) {
        await technicians.setPhoto(user.id, url);
      }
      if (context.mounted) showNotice(context, 'Photo enregistrée.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer le compte ?'),
        content: const Text(
          'Cette action supprime définitivement votre profil, vos pièces d’identité et vos accès.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final functions = context.read<FunctionsClient>();
    final auth = context.read<AuthProvider>();
    final notifications = context.read<NotificationService>();
    try {
      // Le jeton de l'appareil part avant la suppression : sinon une
      // notification pourrait encore arriver sur un compte détruit.
      await notifications.stop();
      await functions.call('deleteMyAccount');
      await auth.signOut();
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, color: AppColors.emeraldDeep),
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
            const Icon(Icons.chevron_right, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key, required this.user});

  final AppUser user;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final TextEditingController _name = TextEditingController(text: widget.user.name);
  late final TextEditingController _phone =
      TextEditingController(text: _digits(widget.user.phone));
  final _bio = TextEditingController();
  final _payoutPhone = TextEditingController();
  String _payoutNetwork = 'ORANGE_BF';
  late String _city =
      burkinaCities.contains(widget.user.city) ? widget.user.city : burkinaCities.first;
  final Set<String> _services = {'electricite'};
  int _price = 5000;
  bool _ready = false;
  bool _loading = false;

  String _digits(String? raw) {
    final normalized = normalizeBfPhone(raw ?? '');
    return isBfPhone(normalized) ? normalized.substring(4) : '';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!widget.user.isTechnician) {
      setState(() => _ready = true);
      return;
    }
    final technicians = context.read<TechnicianService>();
    final tech = await technicians.load(widget.user.id);
    if (!mounted) return;
    if (tech != null) {
      _bio.text = tech.bio;
      _services
        ..clear()
        ..addAll(tech.services.isEmpty ? ['autres'] : tech.services);
      _price = tech.indicativePrice;
      if (burkinaCities.contains(tech.city)) _city = tech.city;
      _payoutPhone.text = _digits(tech.payoutPhone);
      if ((tech.payoutNetwork ?? '').isNotEmpty) _payoutNetwork = tech.payoutNetwork!;
    }
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _bio.dispose();
    _payoutPhone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 2 || !isBfPhone(_phone.text)) {
      showNotice(context, 'Nom ou numéro invalide.', error: true);
      return;
    }
    if (widget.user.isTechnician &&
        _payoutPhone.text.trim().isNotEmpty &&
        !isBfPhone(_payoutPhone.text)) {
      showNotice(context, 'Numéro Mobile Money d’encaissement invalide.', error: true);
      return;
    }
    setState(() => _loading = true);
    final technicians = context.read<TechnicianService>();
    try {
      await technicians.updateProfileFields(
        uid: widget.user.id,
        name: _name.text.trim(),
        phone: normalizeBfPhone(_phone.text),
        city: _city,
        technician: widget.user.isTechnician,
      );
      if (!mounted) return;
      if (widget.user.isTechnician) {
        await technicians.updatePublicProfile(
          uid: widget.user.id,
          name: _name.text.trim(),
          bio: _bio.text.trim(),
          services: _services.toList(),
          indicativePrice: _price,
          city: _city,
          payoutPhone: _payoutPhone.text.trim().isEmpty
              ? null
              : normalizeBfPhone(_payoutPhone.text),
          payoutNetwork: _payoutNetwork,
        );
      }
      if (!mounted) return;
      showNotice(context, 'Profil enregistré.');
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
      appBar: AppBar(title: const Text('Modifier le profil')),
      body: !_ready
          ? const LoadingCenter()
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nom')),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Téléphone', prefixText: '+226 '),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _city,
                  decoration: const InputDecoration(labelText: 'Ville'),
                  items: [
                    for (final city in burkinaCities) DropdownMenuItem(value: city, child: Text(city))
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _city = value);
                  },
                ),
                if (widget.user.isTechnician) ...[
                  const SizedBox(height: 16),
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
                  TextField(
                    controller: _bio,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Présentation'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _payoutNetwork,
                    decoration: const InputDecoration(labelText: 'Réseau d’encaissement'),
                    items: const [
                      DropdownMenuItem(value: 'ORANGE_BF', child: Text('Orange Money BF')),
                      DropdownMenuItem(value: 'MOOV_BF', child: Text('Moov Money BF')),
                      DropdownMenuItem(value: 'TELECEL_BF', child: Text('Telecel Money BF')),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _payoutNetwork = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _payoutPhone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Numéro Mobile Money d’encaissement',
                      prefixText: '+226 ',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('Prix indicatif : $_price F CFA'),
                  Slider(
                    value: _price.toDouble(),
                    min: 1000,
                    max: 50000,
                    divisions: 49,
                    onChanged: (value) => setState(() => _price = value.round()),
                  ),
                ],
                const SizedBox(height: 12),
                PrimaryButton(label: 'Enregistrer', loading: _loading, onPressed: _save),
              ],
            ),
    );
  }
}

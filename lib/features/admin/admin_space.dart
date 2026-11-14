import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/app_theme.dart';
import '../../core/catalog.dart';
import '../../core/money.dart';
import '../../models/app_user.dart';
import '../../models/technician_profile.dart';
import '../../services/admin_service.dart';
import '../../services/functions_client.dart';
import '../../services/storage_service.dart';
import '../../services/technician_service.dart';
import '../../shared/widgets/kit.dart';
import '../profile/profile_flow.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = const [AdminDashboardPage(), AdminValidationPage(), AdminUsersPage(), ProfilePage()];
    return Scaffold(
      body: pages[_index],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.insights_outlined), label: 'Tableau'),
          NavigationDestination(icon: Icon(Icons.verified_outlined), label: 'Dossiers'),
          NavigationDestination(icon: Icon(Icons.people_outline), label: 'Comptes'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profil'),
        ],
      ),
    );
  }
}

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Administration')),
      body: StreamBuilder<Map<String, dynamic>>(
        stream: context.read<AdminService>().watchStats(),
        builder: (context, snap) {
          final stats = snap.data ?? const <String, dynamic>{};
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _Stat('Utilisateurs', '${stats['usersCount'] ?? 0}'),
              _Stat('Missions', '${stats['missionsCount'] ?? 0}'),
              _Stat('Techniciens actifs', '${stats['activeTechnicians'] ?? 0}'),
              _Stat('Revenu enregistré', formatFcfa((stats['revenueXof'] as num?)?.toInt() ?? 0)),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ],
        ),
      ),
    );
  }
}

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Comptes')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: TextField(
              decoration: const InputDecoration(labelText: 'Rechercher'),
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<AppUser>>(
              stream: context.read<AdminService>().watchUsers(),
              builder: (context, snap) {
                final items = (snap.data ?? const <AppUser>[]).where((user) {
                  if (_query.isEmpty) return true;
                  return '${user.name} ${user.email ?? ''} ${user.phone ?? ''}'.toLowerCase().contains(_query);
                }).toList();
                if (items.isEmpty) {
                  return const EmptyState(title: 'Aucun compte', body: 'Les inscriptions apparaîtront ici.');
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final user = items[index];
                    return SoftCard(
                      child: Row(
                        children: [
                          PersonAvatar(url: user.photoUrl, name: user.name),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('${user.role} · ${user.city}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                              ],
                            ),
                          ),
                          TextButton(onPressed: () => _toggle(context, user), child: Text(user.blocked ? 'Débloquer' : 'Bloquer')),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, AppUser user) async {
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('setUserBlocked', {'uid': user.id, 'blocked': !user.blocked});
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }
}

class AdminValidationPage extends StatelessWidget {
  const AdminValidationPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dossiers')),
      body: StreamBuilder<List<TechnicianProfile>>(
        stream: context.read<TechnicianService>().watchPendingValidation(),
        builder: (context, snap) {
          final items = snap.data ?? const <TechnicianProfile>[];
          if (items.isEmpty) {
            return const EmptyState(title: 'File vide', body: 'Aucun technicien en attente de validation.');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final tech = items[index];
              return SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tech.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(tech.services.map((id) => serviceById(id).label).join(' · ')),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: tech.idDocumentPath == null ? null : () => _openDoc(context, tech.idDocumentPath!),
                          child: const Text('Voir la pièce'),
                        ),
                        TextButton(onPressed: () => _decide(context, tech.id, true), child: const Text('Valider')),
                        TextButton(onPressed: () => _decide(context, tech.id, false), child: const Text('Refuser')),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openDoc(BuildContext context, String path) async {
    final storage = context.read<StorageService>();
    try {
      final url = await storage.downloadUrl(path);
      if (!context.mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: Image.network(url),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
        ),
      );
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
  }

  Future<void> _decide(BuildContext context, String uid, bool approved) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approved ? 'Valider ce dossier ?' : 'Refuser ce dossier ?'),
        content: approved
            ? const Text('Le technicien pourra ensuite accepter des missions.')
            : TextField(controller: note, decoration: const InputDecoration(labelText: 'Motif')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmer')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final functions = context.read<FunctionsClient>();
    try {
      await functions.call('validateTechnician', {
        'uid': uid,
        'approved': approved,
        'note': note.text.trim(),
      });
      if (context.mounted) showNotice(context, approved ? 'Dossier validé.' : 'Dossier refusé.');
    } catch (e) {
      if (context.mounted) showNotice(context, '$e', error: true);
    }
    note.dispose();
  }
}

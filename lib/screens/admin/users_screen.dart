import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../models/app_user.dart';
import '../../services/admin_service.dart';
import '../../services/functions_client.dart';
import '../../widgets/ui.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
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
              decoration: const InputDecoration(
                hintText: 'Nom, e-mail ou téléphone',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<AppUser>>(
              stream: context.read<AdminService>().watchUsers(),
              builder: (context, snap) {
                final items = (snap.data ?? const <AppUser>[]).where((user) {
                  if (_query.isEmpty) return true;
                  final blob =
                      '${user.name} ${user.email ?? ''} ${user.phone ?? ''}'
                          .toLowerCase();
                  return blob.contains(_query);
                }).toList();
                if (items.isEmpty) {
                  return const EmptyView(
                    title: 'Aucun compte',
                    body: 'Les inscriptions apparaîtront ici.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final user = items[index];
                    return GdCard(
                      child: Row(
                        children: [
                          AvatarView(url: user.photoUrl, name: user.name),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(user.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text('${user.role} · ${user.city}',
                                    style: const TextStyle(
                                        color: AppColors.muted, fontSize: 12)),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _toggle(context, user),
                            child: Text(user.blocked ? 'Débloquer' : 'Bloquer'),
                          ),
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
    try {
      await context.read<FunctionsClient>().call('setUserBlocked', {
        'uid': user.id,
        'blocked': !user.blocked,
      });
    } catch (e) {
      if (context.mounted) showAppSnack(context, '$e', error: true);
    }
  }
}

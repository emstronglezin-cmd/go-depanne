import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/chat_message.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/mission_service.dart';
import '../../widgets/ui.dart';
import '../mission/chat_screen.dart';

class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key, this.technician = false});

  final bool technician;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    if (user == null) return const SizedBox.shrink();
    final missions = context.read<MissionService>();
    final stream = technician
        ? missions.watchTechnician(user.id)
        : missions.watchClient(user.id);
    return Scaffold(
      appBar: AppBar(title: const Text('Messages')),
      body: StreamBuilder<List<Mission>>(
        stream: stream,
        builder: (context, snap) {
          final items = (snap.data ?? const <Mission>[])
              .where((m) => m.technicianId != null && m.technicianId!.isNotEmpty)
              .toList();
          if (snap.connectionState == ConnectionState.waiting && items.isEmpty) {
            return const Center(child: CircularProgressIndicator(color: AppColors.forest));
          }
          if (items.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.forum_outlined, size: 48, color: AppColors.forest),
                  SizedBox(height: 14),
                  Text(
                    'Aucune discussion',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Le chat s’ouvre entre le client et le dépanneur dès qu’une mission est acceptée.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted, height: 1.4),
                  ),
                ],
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final mission = items[index];
              final peer = technician
                  ? mission.clientName
                  : (mission.technicianName ?? 'Dépanneur');
              return GdCard(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ChatScreen(
                      missionId: mission.id,
                      peerName: peer,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    AvatarView(url: null, name: peer, radius: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            peer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            serviceById(mission.serviceType).label,
                            style: const TextStyle(color: AppColors.muted, fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          _LastLine(missionId: mission.id),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.muted),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _LastLine extends StatelessWidget {
  const _LastLine({required this.missionId});

  final String missionId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ChatMessage>>(
      stream: context.read<MissionService>().watchMessages(missionId),
      builder: (context, snap) {
        final items = snap.data ?? const <ChatMessage>[];
        if (items.isEmpty) {
          return const Text(
            'Ouvrir la discussion',
            style: TextStyle(color: AppColors.forest, fontWeight: FontWeight.w600),
          );
        }
        final last = items.last;
        return Text(
          '${last.text} · ${formatWhen(last.createdAt)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.muted),
        );
      },
    );
  }
}

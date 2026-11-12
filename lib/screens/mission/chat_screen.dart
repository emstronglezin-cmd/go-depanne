import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../models/chat_message.dart';
import '../../models/mission.dart';
import '../../providers/auth_provider.dart';
import '../../services/mission_service.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.missionId, this.peerName});

  final String missionId;
  final String? peerName;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final user = context.read<AuthProvider>().user;
    final value = _text.text.trim();
    if (user == null || value.isEmpty) return;
    _text.clear();
    await context.read<MissionService>().sendMessage(
          missionId: widget.missionId,
          senderId: user.id,
          text: value,
        );
    if (_scroll.hasClients) {
      await _scroll.animateTo(
        _scroll.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  String _title(Mission? mission, bool technician) {
    if (widget.peerName != null && widget.peerName!.isNotEmpty) return widget.peerName!;
    if (mission == null) return 'Discussion';
    if (technician) return mission.clientName;
    return mission.technicianName ?? 'Dépanneur';
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final uid = user?.id;
    return StreamBuilder<Mission?>(
      stream: context.read<MissionService>().watchOne(widget.missionId),
      builder: (context, missionSnap) {
        final mission = missionSnap.data;
        final title = _title(mission, user?.isTechnician == true);
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title),
                if (mission != null)
                  Text(
                    missionStatusLabel(mission.status),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          body: Column(
            children: [
              Expanded(
                child: StreamBuilder<List<ChatMessage>>(
                  stream: context.read<MissionService>().watchMessages(widget.missionId),
                  builder: (context, snap) {
                    final items = snap.data ?? const <ChatMessage>[];
                    if (items.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'Écrivez ici. Seuls le client et le dépanneur de cette mission voient les messages.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.muted, height: 1.4),
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final message = items[index];
                        if (message.senderId == 'system' || message.type == 'system') {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AppColors.sandDeep,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  message.text,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13, height: 1.3),
                                ),
                              ),
                            ),
                          );
                        }
                        final mine = message.senderId == uid;
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                            constraints: const BoxConstraints(maxWidth: 300),
                            decoration: BoxDecoration(
                              color: mine ? AppColors.forest : AppColors.white,
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(18),
                                topRight: const Radius.circular(18),
                                bottomLeft: Radius.circular(mine ? 18 : 4),
                                bottomRight: Radius.circular(mine ? 4 : 18),
                              ),
                              border: mine ? null : Border.all(color: AppColors.line),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  message.text,
                                  style: TextStyle(
                                    color: mine ? Colors.white : AppColors.ink,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  formatWhen(message.createdAt),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: mine ? Colors.white70 : AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            hintText: 'Écrire au dépanneur ou au client',
                          ),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(backgroundColor: AppColors.forest),
                        onPressed: _send,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

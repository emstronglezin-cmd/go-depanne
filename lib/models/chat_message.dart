import '../core/rows.dart';

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    this.type = 'text',
    this.createdAt,
  });

  final String id;
  final String senderId;
  final String text;
  final String type;
  final DateTime? createdAt;

  factory ChatMessage.fromRow(Map<String, dynamic> data, {String? id}) {
    return ChatMessage(
      id: id ?? data['id'] as String? ?? '',
      senderId: (data['sender_id'] ?? data['senderId']) as String? ?? '',
      text: (data['body'] ?? data['text']) as String? ?? '',
      type: data['type'] as String? ?? 'text',
      createdAt: dateOf(data['created_at'] ?? data['createdAt']),
    );
  }
}

String formatWhen(DateTime? date) {
  if (date == null) return '';
  final local = date.toLocal();
  final now = DateTime.now();
  final time =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  if (local.year == now.year &&
      local.month == now.month &&
      local.day == now.day) {
    return "Aujourd'hui · $time";
  }
  final yesterday = now.subtract(const Duration(days: 1));
  if (local.year == yesterday.year &&
      local.month == yesterday.month &&
      local.day == yesterday.day) {
    return 'Hier · $time';
  }
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year} · $time';
}

String normalizeBfPhone(String raw) {
  var value = raw.trim().replaceAll(RegExp(r'[\s\-\.\(\)]'), '');
  if (value.startsWith('00226')) value = '+226${value.substring(5)}';
  if (value.startsWith('226') && !value.startsWith('+')) {
    value = '+$value';
  }
  if (value.startsWith('0') && value.length == 9) {
    value = '+226${value.substring(1)}';
  }
  if (RegExp(r'^\d{8}$').hasMatch(value)) value = '+226$value';
  return value;
}

bool isBfPhone(String raw) {
  return RegExp(r'^\+226\d{8}$').hasMatch(normalizeBfPhone(raw));
}

String displayPhone(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final n = normalizeBfPhone(raw);
  if (!isBfPhone(n)) return raw;
  final local = n.substring(4);
  return '+226 ${local.substring(0, 2)} ${local.substring(2, 4)} '
      '${local.substring(4, 6)} ${local.substring(6)}';
}

String initialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .take(2)
      .toList();
  if (parts.isEmpty) return 'GD';
  return parts.map((p) => p[0].toUpperCase()).join();
}

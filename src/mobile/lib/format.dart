const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Local time such as `Tue 12/29/2026 9:00 AM`.
String formatDateTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final half = local.hour < 12 ? 'AM' : 'PM';
  return '${_days[local.weekday - 1]} ${local.month}/${local.day}/${local.year} '
      '$hour:$minute $half';
}

/// Formats a machine timestamp, or returns it unchanged if it can't be read.
String formatTimestamp(String raw) {
  final time = DateTime.tryParse(raw.trim());
  return time == null ? raw : formatDateTime(time);
}

/// Turns `session_start` into `Session Start`.
String titleCase(String raw) {
  return raw
      .split(RegExp(r'[_\s]+'))
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}

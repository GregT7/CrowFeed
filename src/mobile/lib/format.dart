/// Local time such as `12/29/2026 9:00 AM`.
String formatDateTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final half = local.hour < 12 ? 'AM' : 'PM';
  return '${local.month}/${local.day}/${local.year} $hour:$minute $half';
}

/// Formats a machine timestamp, or returns it unchanged if it can't be read.
String formatTimestamp(String raw) {
  final time = DateTime.tryParse(raw.trim());
  return time == null ? raw : formatDateTime(time);
}

/// Local date and time without the weekday, such as `12/29/2026 9:00 AM`.
String formatClockTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final half = local.hour < 12 ? 'AM' : 'PM';
  return '${local.month}/${local.day}/${local.year} $hour:$minute $half';
}

/// Formats a machine timestamp as [formatClockTime].
String formatClockTimestamp(String raw) {
  final time = DateTime.tryParse(raw.trim());
  return time == null ? raw : formatClockTime(time);
}

/// How long ago [raw] was, such as `10 mins ago`.
String formatAgo(String raw, [DateTime? now]) {
  final time = DateTime.tryParse(raw.trim());
  if (time == null) return raw;
  final delta = (now ?? DateTime.now()).difference(time.toLocal());
  if (delta.inSeconds < 60) return 'just now';
  if (delta.inMinutes < 60) {
    final mins = delta.inMinutes;
    return mins == 1 ? '1 min ago' : '$mins mins ago';
  }
  if (delta.inHours < 24) {
    final hours = delta.inHours;
    return hours == 1 ? '1 hour ago' : '$hours hours ago';
  }
  final days = delta.inDays;
  return days == 1 ? '1 day ago' : '$days days ago';
}

/// A short size such as `12.4 MB`.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// A clock such as `1:05`.
String formatDuration(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
  final hours = total ~/ 3600;
  final minutes = total % 3600 ~/ 60;
  final rest = (total % 60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
  }
  return '$minutes:$rest';
}

/// A spelled-out length of time such as `3 min 20 sec`.
String formatElapsed(int seconds) {
  final total = seconds < 0 ? 0 : seconds;
  final hours = total ~/ 3600;
  final rest = '${total % 3600 ~/ 60} min ${total % 60} sec';
  return hours > 0 ? '$hours hr $rest' : rest;
}

/// Turns `session_start` into `Session Start`.
String titleCase(String raw) {
  return raw
      .split(RegExp(r'[_\s]+'))
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');
}

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const _logsKey = 'feed_logs';
const _notesKey = 'day_notes';

/// One operator feeding mark stored on the phone.
class FeedLog {
  const FeedLog({
    required this.id,
    required this.at,
    required this.success,
    this.note = '',
  });

  final String id;
  final DateTime at;
  final bool success;
  final String note;

  DateTime get day => DateTime(at.year, at.month, at.day);

  Map<String, dynamic> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'success': success,
    'note': note,
  };

  factory FeedLog.fromJson(Map<String, dynamic> json) {
    return FeedLog(
      id: json['id'] as String,
      at: DateTime.parse(json['at'] as String),
      success: json['success'] as bool,
      note: json['note'] as String? ?? '',
    );
  }

  FeedLog copyWith({DateTime? at, bool? success, String? note}) {
    return FeedLog(
      id: id,
      at: at ?? this.at,
      success: success ?? this.success,
      note: note ?? this.note,
    );
  }
}

/// Reads feeding logs saved on this phone.
Future<List<FeedLog>> loadFeedLogs() async {
  final prefs = SharedPreferencesAsync();
  final raw = await prefs.getString(_logsKey);
  if (raw == null || raw.isEmpty) return [];
  final decoded = jsonDecode(raw);
  if (decoded is! List) return [];
  return [
    for (final item in decoded)
      if (item is Map<String, dynamic>) FeedLog.fromJson(item),
  ];
}

/// Writes feeding logs so Days still works when the machine is off.
Future<void> saveFeedLogs(List<FeedLog> logs) async {
  final prefs = SharedPreferencesAsync();
  await prefs.setString(
    _logsKey,
    jsonEncode([for (final log in logs) log.toJson()]),
  );
}

String dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Notes for each day, keyed by [dayKey].
typedef DayNotes = Map<String, List<String>>;

/// Reads each day's notes. A single note saved by an older app carries over.
Future<DayNotes> loadDayNotes() async {
  final prefs = SharedPreferencesAsync();
  final raw = await prefs.getString(_notesKey);
  if (raw == null || raw.isEmpty) return {};
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return {};
  final notes = <String, List<String>>{};
  for (final entry in decoded.entries) {
    final value = entry.value;
    final list = [
      for (final item in value is List ? value : [value])
        if (item is String && item.trim().isNotEmpty) item,
    ];
    if (entry.key is String && list.isNotEmpty) notes[entry.key] = list;
  }
  return notes;
}

/// Writes each day's notes so Days still works when the machine is off.
Future<void> saveDayNotes(DayNotes notes) async {
  final prefs = SharedPreferencesAsync();
  await prefs.setString(_notesKey, jsonEncode(notes));
}

/// Month totals from the logs shown on Days.
class MonthStats {
  const MonthStats({
    required this.daysFed,
    required this.daysSoFar,
    required this.successes,
    required this.fails,
  });

  final int daysFed;
  final int daysSoFar;
  final int successes;
  final int fails;

  int get attempts => successes + fails;

  int get attemptedPercent =>
      daysSoFar == 0 ? 0 : ((daysFed * 100) / daysSoFar).round();

  int get successPercent =>
      attempts == 0 ? 0 : ((successes * 100) / attempts).round();

  int get failPercent => attempts == 0 ? 0 : ((fails * 100) / attempts).round();
}

/// Days in [month] that have already started, or the full month if it is past.
int daysSoFarInMonth(DateTime month, DateTime now) {
  final start = DateTime(month.year, month.month, 1);
  final thisMonth = DateTime(now.year, now.month, 1);
  if (start.isAfter(thisMonth)) return 0;
  if (start.isBefore(thisMonth)) {
    return DateTime(month.year, month.month + 1, 0).day;
  }
  return now.day;
}

MonthStats monthStats(List<FeedLog> logs, DateTime month, DateTime now) {
  final inMonth = [
    for (final log in logs)
      if (log.at.year == month.year && log.at.month == month.month) log,
  ];
  final days = {for (final log in inMonth) log.day};
  return MonthStats(
    daysFed: days.length,
    daysSoFar: daysSoFarInMonth(month, now),
    successes: inMonth.where((log) => log.success).length,
    fails: inMonth.where((log) => !log.success).length,
  );
}

/// Check when a day has a success, X when it was fed with only fails.
bool? dayMark(List<FeedLog> logs, DateTime day) {
  final onDay = [
    for (final log in logs)
      if (log.day == DateTime(day.year, day.month, day.day)) log,
  ];
  if (onDay.isEmpty) return null;
  return onDay.any((log) => log.success);
}

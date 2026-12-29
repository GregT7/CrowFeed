import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One event from GET /logs.
class LogEvent {
  const LogEvent({
    required this.timestamp,
    required this.eventType,
    required this.summary,
    this.part = '',
  });

  final String timestamp;
  final String eventType;
  final String summary;
  final String part;

  factory LogEvent.fromJson(Map<String, dynamic> json) {
    final type = '${json['event_type'] ?? ''}';
    final extras = json['extras'];
    final part = '${json['part'] ?? (extras is Map ? extras['part'] ?? '' : '')}';
    final detail = '${json['detail'] ?? (extras is Map ? extras['detail'] ?? '' : '')}';
    final foods = json['foods_dispensed'];
    final foodText = foods is List && foods.isNotEmpty ? foods.join(', ') : '';
    final rolls = extras is Map && extras['rolls_left'] != null
        ? 'rolls ${extras['rolls_left']}'
        : '';
    final bits = [
      type,
      if (part.isNotEmpty) part,
      if (detail.isNotEmpty) detail,
      if (foodText.isNotEmpty) foodText,
      if (rolls.isNotEmpty) rolls,
    ];
    return LogEvent(
      timestamp: '${json['timestamp'] ?? ''}',
      eventType: type,
      part: part,
      summary: bits.join(' · '),
    );
  }
}

/// Latest temperature and free memory from GET /logs/stats.
class LogStats {
  const LogStats({this.temperatureC, this.freeMemoryBytes, this.timestamp});

  final double? temperatureC;
  final int? freeMemoryBytes;
  final String? timestamp;

  factory LogStats.fromJson(Map<String, dynamic> json) {
    final temp = json['temperature_c'];
    final memory = json['free_memory_bytes'];
    return LogStats(
      temperatureC: temp is num ? temp.toDouble() : null,
      freeMemoryBytes: memory is num ? memory.toInt() : null,
      timestamp: json['timestamp'] as String?,
    );
  }

  String get temperatureLabel =>
      temperatureC == null ? '—' : '${temperatureC!.toStringAsFixed(1)} °C';

  String get memoryLabel {
    final bytes = freeMemoryBytes;
    if (bytes == null) return '—';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB free';
  }
}

/// Filters sent to GET /logs.
class LogQuery {
  const LogQuery({
    this.eventType = '',
    this.text = '',
    this.since = '',
    this.limit = '50',
    this.part = '',
  });

  final String eventType;
  final String text;
  final String since;
  final String limit;
  final String part;

  Map<String, String> toQuery() {
    return {
      if (eventType.trim().isNotEmpty) 'event_type': eventType.trim(),
      if (text.trim().isNotEmpty) 'text': text.trim(),
      if (since.trim().isNotEmpty) 'since': since.trim(),
      if (limit.trim().isNotEmpty) 'limit': limit.trim(),
      if (part.trim().isNotEmpty) 'part': part.trim(),
    };
  }
}

/// One live snapshot of filtered events plus temperature and free memory.
class LogSnapshot {
  const LogSnapshot({required this.events, required this.stats});

  final List<LogEvent> events;
  final LogStats stats;

  factory LogSnapshot.fromJson(Map<String, dynamic> json) {
    final events = json['events'];
    return LogSnapshot(
      events: [
        if (events is List)
          for (final item in events)
            if (item is Map) LogEvent.fromJson(Map<String, dynamic>.from(item)),
      ],
      stats: LogStats.fromJson(json),
    );
  }
}

/// Reads logs and stats from the machine Flask server.
class LogsClient {
  LogsClient({HttpClient? http}) : _http = http ?? HttpClient();

  final HttpClient _http;

  Future<List<LogEvent>> fetchLogs(Uri machine, LogQuery query) async {
    final uri = machine.replace(
      path: '/logs',
      queryParameters: query.toQuery().isEmpty ? null : query.toQuery(),
    );
    final payload = await _getJson(uri);
    final events = payload['events'];
    if (events is! List) return const [];
    return [
      for (final item in events)
        if (item is Map) LogEvent.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<LogStats> fetchStats(Uri machine) async {
    final payload = await _getJson(machine.replace(path: '/logs/stats'));
    return LogStats.fromJson(payload);
  }

  Future<LogSnapshot> fetchSnapshot(Uri machine, LogQuery query) async {
    final stats = await fetchStats(machine);
    final events = await fetchLogs(machine, query);
    return LogSnapshot(events: events, stats: stats);
  }

  /// Live SSE snapshots from GET /logs/stream. Filters stay on the query string.
  Stream<LogSnapshot> watchLogs(Uri machine, LogQuery query) async* {
    final params = query.toQuery();
    final uri = machine.replace(
      path: '/logs/stream',
      queryParameters: params.isEmpty ? null : params,
    );
    final request = await _http.getUrl(uri);
    request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
    final response = await request.close().timeout(const Duration(seconds: 5));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('/logs/stream returned ${response.statusCode}');
    }
    var pending = '';
    await for (final chunk in response.transform(utf8.decoder)) {
      pending += chunk.replaceAll('\r\n', '\n');
      while (true) {
        final split = pending.indexOf('\n\n');
        if (split < 0) break;
        final block = pending.substring(0, split);
        pending = pending.substring(split + 2);
        final snapshot = snapshotFromSse(block);
        if (snapshot != null) yield snapshot;
      }
    }
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final request = await _http.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 5));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('${uri.path} returned ${response.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('expected a JSON object');
    }
    return decoded;
  }

  void close() => _http.close(force: true);
}

/// Parses one SSE block from GET /logs/stream.
LogSnapshot? snapshotFromSse(String block) {
  final data = <String>[];
  for (final line in block.split('\n')) {
    if (line.startsWith('data:')) {
      data.add(line.substring(5).trimLeft());
    }
  }
  if (data.isEmpty) return null;
  final decoded = jsonDecode(data.join('\n'));
  if (decoded is! Map) return null;
  return LogSnapshot.fromJson(Map<String, dynamic>.from(decoded));
}

import 'dart:convert';
import 'dart:io';

/// One event from GET /logs.
class LogEvent {
  const LogEvent({
    required this.timestamp,
    required this.eventType,
    required this.summary,
  });

  final String timestamp;
  final String eventType;
  final String summary;

  factory LogEvent.fromJson(Map<String, dynamic> json) {
    final type = '${json['event_type'] ?? ''}';
    final foods = json['foods_dispensed'];
    final foodText = foods is List && foods.isNotEmpty ? foods.join(', ') : '';
    final extras = json['extras'];
    final rolls = extras is Map && extras['rolls_left'] != null
        ? 'rolls ${extras['rolls_left']}'
        : '';
    final bits = [type, if (foodText.isNotEmpty) foodText, if (rolls.isNotEmpty) rolls];
    return LogEvent(
      timestamp: '${json['timestamp'] ?? ''}',
      eventType: type,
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
  });

  final String eventType;
  final String text;
  final String since;
  final String limit;

  Map<String, String> toQuery() {
    return {
      if (eventType.trim().isNotEmpty) 'event_type': eventType.trim(),
      if (text.trim().isNotEmpty) 'text': text.trim(),
      if (since.trim().isNotEmpty) 'since': since.trim(),
      if (limit.trim().isNotEmpty) 'limit': limit.trim(),
    };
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

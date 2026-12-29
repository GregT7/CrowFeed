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
    final part = '${json['part'] ?? ''}';
    final detail = '${json['detail'] ?? ''}';
    final foods = json['foods_dispensed'];
    final foodText = foods is List && foods.isNotEmpty ? foods.join(', ') : '';
    final bits = [
      type,
      if (part.isNotEmpty) part,
      if (detail.isNotEmpty) detail,
      if (foodText.isNotEmpty) foodText,
    ];
    return LogEvent(
      timestamp: '${json['timestamp'] ?? ''}',
      eventType: type,
      part: part,
      summary: bits.join(' · '),
    );
  }
}

/// Reads machine logs from GET /logs.
class LogsClient {
  LogsClient({HttpClient? http}) : _http = http ?? HttpClient();

  final HttpClient _http;

  Future<List<LogEvent>> fetchLogs(Uri machine, {String part = ''}) async {
    final query = <String, String>{
      if (part.trim().isNotEmpty) 'part': part.trim(),
      'limit': '200',
    };
    final uri = machine.replace(path: '/logs', queryParameters: query);
    final request = await _http.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 8));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('/logs returned ${response.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('/logs was not a JSON object');
    }
    final events = decoded['events'];
    if (events is! List) return const [];
    return [
      for (final item in events)
        if (item is Map) LogEvent.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  void close() => _http.close(force: true);
}

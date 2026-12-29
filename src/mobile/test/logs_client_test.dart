import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/logs/logs_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads /logs and /logs/stats from a local server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/logs/stats') {
        request.response.write(
          jsonEncode({
            'ok': true,
            'temperature_c': 41.5,
            'free_memory_bytes': 2048,
          }),
        );
      } else if (request.uri.path == '/logs') {
        request.response.write(
          jsonEncode({
            'ok': true,
            'events': [
              {
                'timestamp': '2026-12-29T00:00:00+00:00',
                'event_type':
                    request.uri.queryParameters['event_type'] ?? 'round_win',
                'foods_dispensed': ['peanuts'],
                'extras': {'rolls_left': 9},
              },
            ],
          }),
        );
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });

    final client = LogsClient();
    addTearDown(client.close);
    final machine = Uri.parse('http://127.0.0.1:${server.port}');
    final stats = await client.fetchStats(machine);
    expect(stats.temperatureC, 41.5);
    final logs = await client.fetchLogs(
      machine,
      const LogQuery(eventType: 'round_lose', limit: '10'),
    );
    expect(logs, hasLength(1));
    expect(logs.first.eventType, 'round_lose');
  });
}

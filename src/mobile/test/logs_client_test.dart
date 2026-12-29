import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/logs/logs_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads /logs and /logs/stats from a local server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? seenPart;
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
        seenPart = request.uri.queryParameters['part'];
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
                'part': seenPart ?? '',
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

    final filtered = await client.fetchLogs(
      machine,
      const LogQuery(part: 'camera', limit: '10'),
    );
    expect(seenPart, 'camera');
    expect(filtered.single.part, 'camera');
  });

  test('reads live snapshots from /logs/stream', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path != '/logs/stream') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write(
        'data: ${jsonEncode({
          'ok': true,
          'temperature_c': 40.0,
          'free_memory_bytes': 1024,
          'events': [
            {
              'timestamp': '2026-12-29T00:00:00+00:00',
              'event_type': request.uri.queryParameters['event_type'] ?? 'session_start',
              'foods_dispensed': [],
            },
          ],
        })}\n\n',
      );
      await request.response.flush();
      request.response.write(
        'data: ${jsonEncode({
          'ok': true,
          'temperature_c': 44.0,
          'free_memory_bytes': 512,
          'events': [
            {
              'timestamp': '2026-12-29T00:01:00+00:00',
              'event_type': 'round_win',
              'foods_dispensed': ['peanuts'],
            },
          ],
        })}\n\n',
      );
      await request.response.close();
    });

    final client = LogsClient();
    addTearDown(client.close);
    final machine = Uri.parse('http://127.0.0.1:${server.port}');
    final snapshots = await client
        .watchLogs(machine, const LogQuery(eventType: 'round_win'))
        .toList();
    expect(snapshots, hasLength(2));
    expect(snapshots.first.stats.temperatureC, 40.0);
    expect(snapshots.last.stats.temperatureC, 44.0);
    expect(snapshots.last.events.single.eventType, 'round_win');
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/logs/logs_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('loads /logs from the machine and sends the part filter', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    String? seenPart;
    server.listen((request) async {
      expect(request.uri.path, '/logs');
      seenPart = request.uri.queryParameters['part'];
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'ok': true,
            'part': seenPart ?? '',
            'events': [
              {
                'timestamp': 't',
                'event_type': 'health_check',
                'part': 'camera',
                'detail': 'JPEG frame',
              },
            ],
          }),
        );
      await request.response.close();
    });

    final client = LogsClient();
    addTearDown(client.close);
    final events = await client.fetchLogs(
      Uri.parse('http://127.0.0.1:${server.port}'),
      part: 'camera',
    );
    expect(seenPart, 'camera');
    expect(events.single.part, 'camera');
    expect(events.single.summary, contains('JPEG frame'));
  });
}

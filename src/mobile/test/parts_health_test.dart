import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/health/parts_health.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('loads /health/parts from the machine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.uri.path, '/health/parts');
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'ok': true,
            'parts': [
              {'name': 'mic', 'ok': true, 'detail': 'PCM samples'},
            ],
          }),
        );
      await request.response.close();
    });

    final report = await fetchPartsHealth(
      Uri.parse('http://127.0.0.1:${server.port}'),
    );
    expect(report.ok, isTrue);
    expect(report.parts.single.name, 'mic');
    expect(report.parts.single.detail, 'PCM samples');
  });
}

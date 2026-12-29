import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/live_view/cameras.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('loads /cameras from the machine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      expect(request.uri.path, '/cameras');
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'ok': true,
            'main': 'csi',
            'cameras': [
              {'id': 'csi', 'name': 'CSI camera'},
              {'id': 'usb', 'name': 'USB camera'},
            ],
          }),
        );
      await request.response.close();
    });

    final listed = await fetchCameras(
      Uri.parse('http://127.0.0.1:${server.port}'),
    );
    expect(listed.main, 'csi');
    expect(listed.cameras.map((camera) => camera.id), ['csi', 'usb']);
    expect(listed.cameras.last.name, 'USB camera');
  });
}

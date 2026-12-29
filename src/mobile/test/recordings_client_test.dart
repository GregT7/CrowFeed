import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowfeed/recordings/recordings_client.dart';
import 'package:flutter_test/flutter_test.dart';

final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);

void main() {
  late HttpServer server;
  late RecordingsClient client;
  var recording = false;
  var folders = <Map<String, Object>>[];

  setUp(() async {
    recording = false;
    folders = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      request.response.headers.contentType = ContentType.json;
      if (path == '/recordings' && request.method == 'GET') {
        request.response.write(
          jsonEncode({
            'ok': true,
            'recording': recording,
            'current': recording ? 'session' : null,
            'folders': folders,
          }),
        );
      } else if (path == '/recordings/start') {
        recording = true;
        request.response.write(
          jsonEncode({'ok': true, 'recording': true, 'folder': 'session'}),
        );
      } else if (path == '/recordings/stop') {
        recording = false;
        folders = [
          {
            'name': 'session',
            'created': '2026-01-01T00:00:00+00:00',
            'updated': '2026-01-01T00:00:02+00:00',
            'main_still': 'still.jpg',
            'files': [
              {'name': 'camera.avi', 'kind': 'video', 'size': 12},
            ],
          },
        ];
        request.response.write(
          jsonEncode({'ok': true, 'recording': false, 'folder': 'session'}),
        );
      } else if (path == '/recordings/rename') {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        folders[0]['name'] = body['name'] as String;
        request.response.write(jsonEncode({'ok': true, 'folder': body['name']}));
      } else if (path.endsWith('/preview')) {
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(_jpeg);
      } else {
        request.response.statusCode = 404;
        request.response.write(jsonEncode({'ok': false, 'error': 'missing'}));
      }
      await request.response.close();
    });
    client = RecordingsClient(Uri.parse('http://127.0.0.1:${server.port}'));
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('starts, stops, lists, renames, and fetches a preview', () async {
    await client.start();
    var list = await client.list();
    expect(list.recording, isTrue);

    await client.stop();
    list = await client.list();
    expect(list.recording, isFalse);
    expect(list.folders.single.name, 'session');

    await client.renameFolder('session', 'renamed');
    list = await client.list();
    expect(list.folders.single.name, 'renamed');

    expect(await client.preview('renamed'), _jpeg);
  });
}

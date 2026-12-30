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
  final requested = <String?>[];

  setUp(() async {
    recording = false;
    folders = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      if (path.contains('/playback')) {
        requested.add(request.uri.queryParameters['file']);
      }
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
            'main_still': 'main_camera_still.jpg',
            'files': [
              {'name': 'main_camera.avi', 'kind': 'video', 'size': 12},
            ],
          },
        ];
        request.response.write(
          jsonEncode({'ok': true, 'recording': false, 'folder': 'session'}),
        );
      } else if (path == '/recordings/rename') {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        folders[0]['name'] = body['name'] as String;
        request.response.write(
          jsonEncode({'ok': true, 'folder': body['name']}),
        );
      } else if (path == '/recordings/rename_file') {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        request.response.write(
          jsonEncode({
            'ok': true,
            'folder': body['folder'],
            'file': body['name'],
          }),
        );
      } else if (path.endsWith('/playback')) {
        request.response.write(
          jsonEncode({
            'ok': true,
            'folder': 'renamed',
            'fps': 8,
            'frame_count': 1,
            'duration': 0.1,
            'sample_rate': 16000,
            'channels': 1,
            'sample_width': 2,
            'video_start': 1.0,
            'audio_start': 1.0,
            'has_video': true,
            'has_audio': true,
            'camera': 'main_camera.avi',
            'mic': 'microphone.wav',
            'logs': 'machine_logs.jsonl',
          }),
        );
      } else if (path.contains('/playback/frame/')) {
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(_jpeg);
      } else if (path.endsWith('/playback/frames')) {
        request.response.add([1, 2, 3]);
      } else if (path.endsWith('/playback/audio')) {
        request.response.headers.contentType = ContentType('audio', 'wav');
        request.response.add([0x52, 0x49, 0x46, 0x46]);
      } else if (path == '/recordings/combine') {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        request.response.write(
          jsonEncode({
            'ok': true,
            'folder': body['folder'],
            'state': 'working',
            'sources': body['sources'],
          }),
        );
      } else if (path == '/recordings/combine/settings') {
        final body = request.method == 'PUT'
            ? jsonDecode(await utf8.decodeStream(request)) as Map
            : {'enabled': false, 'sources': combineSources};
        request.response.write(jsonEncode({'ok': true, ...body}));
      } else if (path.endsWith('/combine')) {
        request.response.write(
          jsonEncode({
            'ok': true,
            'state': 'done',
            'file': 'combined.mp4',
            'sources': ['camera', 'mic'],
          }),
        );
      } else if (path.endsWith('/combine/file') || path.contains('/files/')) {
        request.response.add([0, 0, 0, 24]);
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

    await client.renameFile('renamed', 'microphone.wav', 'room.wav');
    final info = await client.playback('renamed');
    expect(info.hasVideo, isTrue);
    expect(info.mic, 'microphone.wav');
    expect(await client.playbackFrame('renamed', 0), _jpeg);
    expect(await client.playbackAudio('renamed'), [0x52, 0x49, 0x46, 0x46]);

    final started = await client.combine('renamed', ['camera', 'mic']);
    expect(started.state, 'working');
    expect(started.sources, ['camera', 'mic']);
    expect((await client.combineStatus('renamed')).file, 'combined.mp4');
    expect((await client.autoCombine()).enabled, isFalse);
    final auto = await client.saveAutoCombine(
      const AutoCombine(enabled: true, sources: ['screen']),
    );
    expect(auto.enabled, isTrue);
    expect(auto.sources, ['screen']);

    final dir = await Directory.systemTemp.createTemp('crowfeed');
    addTearDown(() => dir.delete(recursive: true));
    final video = File('${dir.path}/video.mp4');
    await client.downloadCombined('renamed', video);
    expect(await video.readAsBytes(), [0, 0, 0, 24]);
    final file = File('${dir.path}/main_camera.avi');
    await client.download('renamed', 'main_camera.avi', file);
    expect(await file.readAsBytes(), [0, 0, 0, 24]);
  });

  test('asks for playback of one file', () async {
    requested.clear();
    const file = 'game display.mp4';
    await client.playback('renamed', file: file);
    await client.playbackFrame('renamed', 0, file: file);
    expect(await client.playbackFrames('renamed', file: file), [1, 2, 3]);
    await client.playbackAudio('renamed', file: file);
    expect(requested, [file, file, file, file]);
  });
}

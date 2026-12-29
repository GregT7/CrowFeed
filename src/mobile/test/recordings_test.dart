import 'dart:typed_data';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/format.dart';
import 'package:crowfeed/recordings/recording_media.dart';
import 'package:crowfeed/recordings/recordings_client.dart';
import 'package:crowfeed/recordings/recordings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// 1x1 JPEG so Image.memory can decode the fake preview.
final _jpeg = Uint8List.fromList([
  0xff,
  0xd8,
  0xff,
  0xe0,
  0x00,
  0x10,
  0x4a,
  0x46,
  0x49,
  0x46,
  0x00,
  0x01,
  0x01,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0xff,
  0xdb,
  0x00,
  0x43,
  0x00,
  0x08,
  0x06,
  0x06,
  0x07,
  0x06,
  0x05,
  0x08,
  0x07,
  0x07,
  0x07,
  0x09,
  0x09,
  0x08,
  0x0a,
  0x0c,
  0x14,
  0x0d,
  0x0c,
  0x0b,
  0x0b,
  0x0c,
  0x19,
  0x12,
  0x13,
  0x0f,
  0x14,
  0x1d,
  0x1a,
  0x1f,
  0x1e,
  0x1d,
  0x1a,
  0x1c,
  0x1c,
  0x20,
  0x24,
  0x2e,
  0x27,
  0x20,
  0x22,
  0x2c,
  0x23,
  0x1c,
  0x1c,
  0x28,
  0x37,
  0x29,
  0x2c,
  0x30,
  0x31,
  0x34,
  0x34,
  0x34,
  0x1f,
  0x27,
  0x39,
  0x3d,
  0x38,
  0x32,
  0x3c,
  0x2e,
  0x33,
  0x34,
  0x32,
  0xff,
  0xc0,
  0x00,
  0x0b,
  0x08,
  0x00,
  0x01,
  0x00,
  0x01,
  0x01,
  0x01,
  0x11,
  0x00,
  0xff,
  0xc4,
  0x00,
  0x14,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x08,
  0xff,
  0xc4,
  0x00,
  0x14,
  0x10,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0xff,
  0xda,
  0x00,
  0x08,
  0x01,
  0x01,
  0x00,
  0x00,
  0x3f,
  0x00,
  0x7f,
  0xff,
  0xd9,
]);

RecordingFolder _folder({
  required String name,
  required String created,
  required String updated,
}) {
  return RecordingFolder(
    name: name,
    created: created,
    updated: updated,
    mainStill: 'still.jpg',
    files: [
      RecordingFile(name: 'camera.avi', kind: 'video', size: 10),
      RecordingFile(name: 'mic.wav', kind: 'audio', size: 10),
      RecordingFile(name: 'logs.jsonl', kind: 'logs', size: 10),
    ],
  );
}

void main() {
  setUp(() {
    AppCache.instance = AppCache();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('sorts folders by created or updated, either way', () {
    final folders = [
      _folder(name: 'b', created: '2026-01-02', updated: '2026-01-04'),
      _folder(name: 'a', created: '2026-01-01', updated: '2026-01-05'),
    ];
    expect(
      sortFolders(
        folders,
        RecordingSortField.created,
        RecordingSortOrder.ascending,
      ).map((folder) => folder.name),
      ['a', 'b'],
    );
    expect(
      sortFolders(
        folders,
        RecordingSortField.updated,
        RecordingSortOrder.descending,
      ).map((folder) => folder.name),
      ['a', 'b'],
    );
  });

  testWidgets('lists folders and opens a folder', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _FakeClient([
      _folder(
        name: 'morning',
        created: '2026-01-01T00:00:00+00:00',
        updated: '2026-01-01T00:01:00+00:00',
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: RecordingsScreen(client: client)),
    );
    await tester.pumpAndSettle();

    expect(find.text('morning'), findsOneWidget);
    expect(find.textContaining('Start'), findsNothing);
    expect(
      find.textContaining(formatTimestamp('2026-01-01T00:00:00+00:00')),
      findsOneWidget,
    );

    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();
    expect(find.text('camera.avi'), findsOneWidget);
    expect(find.text('mic.wav'), findsOneWidget);
    expect(find.text('logs.jsonl'), findsOneWidget);
    expect(find.byIcon(Icons.audiotrack), findsOneWidget);
    expect(find.byIcon(Icons.list_alt), findsOneWidget);
    expect(find.text('Play Recording'), findsOneWidget);
    expect(find.byTooltip('Rename File'), findsNWidgets(3));
    await tester.scrollUntilVisible(find.text('Export Combined File'), 200);
    expect(find.text('Export Combined File'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Play Recording'), -200);
    await tester.tap(find.text('Play Recording'));
    await tester.pumpAndSettle();
    expect(find.text('Play morning'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(client.files, 1);
    expect(client.frames, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(home: RecordingsScreen(client: client)),
    );
    await tester.pumpAndSettle();
    expect(find.text('morning'), findsOneWidget);
    expect(client.lists, 1);
    expect(client.previews, 2);
  });

  test('reads frames from an AVI', () {
    final frames = parseAviFrames(_aviBytes());
    expect(frames, hasLength(1));
    expect(frames.single, _jpeg);
  });

  test('reads PCM from a WAV header', () {
    final wav = parseWav(_wavBytes());
    expect(wav, isNotNull);
    expect(wav!.sampleRate, 16000);
    expect(wav.pcm.length, 4);
  });

  testWidgets('asks for the live-view address when none is saved', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: RecordingsScreen()));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Connect to the machine on Live first so this phone knows its address.',
      ),
      findsOneWidget,
    );
  });
}

class _FakeClient extends RecordingsClient {
  _FakeClient(this._folders) : super(Uri.parse('http://127.0.0.1:9'));

  final List<RecordingFolder> _folders;
  bool recording = false;
  bool started = false;
  List<String>? exported;
  int lists = 0;
  int previews = 0;
  int files = 0;
  int frames = 0;

  @override
  Future<Uint8List> fetchFile(String folder, String file) async {
    files += 1;
    return _aviBytes();
  }

  @override
  Future<RecordingList> list() async {
    lists += 1;
    return RecordingList(
      recording: recording,
      current: recording ? 'live' : null,
      folders: _folders,
    );
  }

  @override
  Future<void> start() async {
    started = true;
    recording = true;
  }

  @override
  Future<void> stop() async {
    recording = false;
  }

  @override
  Future<void> renameFile(String folder, String file, String name) async {}

  @override
  Future<PlaybackInfo> playback(String folder) async {
    return PlaybackInfo(
      folder: folder,
      fps: 8,
      frameCount: 1,
      duration: 0.1,
      sampleRate: 16000,
      channels: 1,
      sampleWidth: 2,
      videoStart: 0,
      audioStart: 0,
      hasVideo: true,
      hasAudio: true,
      camera: 'camera.avi',
      mic: 'mic.wav',
      logs: 'logs.jsonl',
    );
  }

  @override
  Future<Uint8List> playbackFrame(String folder, int index) async {
    frames += 1;
    return _jpeg;
  }

  @override
  Future<Uint8List> playbackAudio(String folder) async => _wavBytes();

  @override
  Future<ExportResult> exportCombined(
    String folder,
    List<String> sources,
  ) async {
    exported = sources;
    return ExportResult(
      folder: folder,
      file: 'combined.zip',
      sources: sources,
      size: 4,
    );
  }

  @override
  Future<Uint8List> fetchExport(String folder) async =>
      Uint8List.fromList([0x50, 0x4b, 0x03, 0x04]);

  @override
  Future<Uint8List> preview(String folder, [String? file]) async {
    previews += 1;
    return _jpeg;
  }

  @override
  void close() {}
}

Uint8List _aviBytes() {
  final size = ByteData(4)..setUint32(0, _jpeg.length, Endian.little);
  return Uint8List.fromList([
    ...'movi'.codeUnits,
    ...'00dc'.codeUnits,
    ...size.buffer.asUint8List(),
    ..._jpeg,
    if (_jpeg.length.isOdd) 0,
    ...'idx1'.codeUnits,
    0,
    0,
    0,
    0,
  ]);
}

Uint8List _wavBytes() {
  final bytes = BytesBuilder();
  void ascii(String text) => bytes.add(text.codeUnits);
  void u16(int value) => bytes.add([value & 0xff, (value >> 8) & 0xff]);
  void u32(int value) => bytes.add([
    value & 0xff,
    (value >> 8) & 0xff,
    (value >> 16) & 0xff,
    (value >> 24) & 0xff,
  ]);
  ascii('RIFF');
  u32(40);
  ascii('WAVE');
  ascii('fmt ');
  u32(16);
  u16(1);
  u16(1);
  u32(16000);
  u32(32000);
  u16(2);
  u16(16);
  ascii('data');
  u32(4);
  bytes.add([0, 0, 0, 0]);
  return bytes.takeBytes();
}

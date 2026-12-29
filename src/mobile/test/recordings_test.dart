import 'dart:typed_data';

import 'package:crowfeed/recordings/recordings_client.dart';
import 'package:crowfeed/recordings/recordings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// 1x1 JPEG so Image.memory can decode the fake preview.
final _jpeg = Uint8List.fromList([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xff, 0xdb, 0x00, 0x43,
  0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09,
  0x09, 0x08, 0x0a, 0x0c, 0x14, 0x0d, 0x0c, 0x0b, 0x0b, 0x0c, 0x19, 0x12,
  0x13, 0x0f, 0x14, 0x1d, 0x1a, 0x1f, 0x1e, 0x1d, 0x1a, 0x1c, 0x1c, 0x20,
  0x24, 0x2e, 0x27, 0x20, 0x22, 0x2c, 0x23, 0x1c, 0x1c, 0x28, 0x37, 0x29,
  0x2c, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1f, 0x27, 0x39, 0x3d, 0x38, 0x32,
  0x3c, 0x2e, 0x33, 0x34, 0x32, 0xff, 0xc0, 0x00, 0x0b, 0x08, 0x00, 0x01,
  0x00, 0x01, 0x01, 0x01, 0x11, 0x00, 0xff, 0xc4, 0x00, 0x14, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x08, 0xff, 0xc4, 0x00, 0x14, 0x10, 0x01, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0xff, 0xda, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3f, 0x00,
  0x7f, 0xff, 0xd9,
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

  testWidgets('lists folders, starts recording, and opens a folder', (
    tester,
  ) async {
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
    expect(find.text('Start recording'), findsOneWidget);

    await tester.tap(find.text('Start recording'));
    await tester.pumpAndSettle();
    expect(client.started, isTrue);
    expect(find.text('Stop recording'), findsOneWidget);

    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();
    expect(find.text('camera.avi'), findsOneWidget);
    expect(find.text('mic.wav'), findsOneWidget);
    expect(find.text('logs.jsonl'), findsOneWidget);
    expect(find.byIcon(Icons.audiotrack), findsOneWidget);
    expect(find.byIcon(Icons.list_alt), findsOneWidget);
  });

  testWidgets('asks for the live-view address when none is saved', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: RecordingsScreen()));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Watch the machine on Live first so this phone knows its address.',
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

  @override
  Future<RecordingList> list() async {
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
  Future<Uint8List> preview(String folder, [String? file]) async => _jpeg;

  @override
  void close() {}
}

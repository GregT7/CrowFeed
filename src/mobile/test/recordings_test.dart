import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/format.dart';
import 'package:crowfeed/recordings/file_screen.dart';
import 'package:crowfeed/recordings/phone_export.dart';
import 'package:crowfeed/recordings/playback_screen.dart';
import 'package:crowfeed/recordings/recording_media.dart';
import 'package:crowfeed/recordings/recordings_client.dart';
import 'package:crowfeed/recordings/recordings_screen.dart';
import 'package:crowfeed/theme.dart';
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

Future<void> _openFiles(WidgetTester tester) async {
  final toggle = find.byKey(const Key('files-toggle'));
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

RecordingFolder _folder({
  required String name,
  required String created,
  required String updated,
}) {
  return RecordingFolder(
    name: name,
    created: created,
    updated: updated,
    mainStill: 'main_camera_still.jpg',
    files: [
      RecordingFile(name: 'main_camera.avi', kind: 'video', size: 10),
      RecordingFile(name: 'microphone.wav', kind: 'audio', size: 10),
      RecordingFile(name: 'machine_logs.jsonl', kind: 'logs', size: 10),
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
    expect(find.textContaining('Last Updated:'), findsOneWidget);
    expect(
      find.textContaining(
        'Created: ${formatClockTimestamp('2026-01-01T00:00:00+00:00')}',
      ),
      findsOneWidget,
    );
    final subtitle = tester.widget<Text>(
      find.textContaining('Created: ${formatClockTimestamp('2026-01-01T00:00:00+00:00')}'),
    );
    expect(subtitle.data!.indexOf('Created:'), lessThan(subtitle.data!.indexOf('Last Updated:')));
    expect(find.byIcon(Icons.folder), findsWidgets);
    expect(find.byType(Image), findsWidgets);

    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();
    expect(find.text('Files (3)'), findsOneWidget);
    expect(find.text('main_camera.avi'), findsNothing);
    await _openFiles(tester);
    expect(find.text('main_camera.avi'), findsOneWidget);
    expect(find.text('microphone.wav'), findsOneWidget);
    expect(find.text('machine_logs.jsonl'), findsOneWidget);
    expect(find.byIcon(Icons.audiotrack), findsOneWidget);
    expect(find.byIcon(Icons.list_alt), findsOneWidget);
    expect(find.text('Play Recording'), findsNothing);
    expect(find.byType(RecordingPlayer), findsOneWidget);
    expect(find.text('Rename Folder'), findsNothing);
    expect(find.byTooltip('Rename Folder'), findsOneWidget);
    expect(find.text('Created At:'), findsOneWidget);
    expect(find.byType(PixelStat), findsNWidgets(8));
    expect(find.text('Total Files:'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Total Files:')).dy,
      lessThan(tester.getTopLeft(find.byType(RecordingPlayer)).dy),
    );
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(client.decoded, contains(null));
    expect(client.frames, 0);
    expect(find.byTooltip('Rename File'), findsNWidgets(3));
    expect(find.text('Export Files to Phone'), findsOneWidget);
    expect(
      tester.widget(find.byKey(const Key('export-files'))),
      isA<FilledButton>(),
    );

    final tile = tester.widget<PixelTile>(
      find.byKey(const Key('file-microphone.wav')),
    );
    expect(tile.border, Pixel.teal);
    final icon = tester.widget<PixelIcon>(
      find.byWidgetPredicate(
        (widget) => widget is PixelIcon && widget.icon == Icons.audiotrack,
      ),
    );
    expect(icon.color, Pixel.teal);

    await tester.scrollUntilVisible(find.text('Save Video to Photos'), 200);
    expect(find.text('Save Video to Photos'), findsOneWidget);
    expect(find.byType(RecordingPlayer), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(home: RecordingsScreen(client: client)),
    );
    await tester.pumpAndSettle();
    expect(find.text('morning'), findsOneWidget);
    expect(client.lists, 1);
    expect(client.previews, 2);
  });

  testWidgets('exports files to the phone and saves a combined video', (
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
    final phone = _FakePhone();
    await tester.pumpWidget(
      MaterialApp(
        home: RecordingsScreen(
          client: client,
          phone: phone,
          pollEvery: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Export Files to Phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export Files to Phone'));
    await tester.pumpAndSettle();
    expect(client.downloaded, [
      'main_camera.avi',
      'microphone.wav',
      'machine_logs.jsonl',
    ]);
    expect(phone.shared, 3);

    client.downloaded.clear();
    await _openFiles(tester);
    await tester.ensureVisible(find.byTooltip('Export File to Phone').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Export File to Phone').first);
    await tester.pumpAndSettle();
    expect(client.downloaded, ['main_camera.avi']);

    final mic = find.byKey(const Key('source-mic'));
    await tester.scrollUntilVisible(mic, 200);
    await tester.pumpAndSettle();
    await tester.tap(mic);
    await tester.pumpAndSettle();
    final auto = find.byKey(const Key('auto-combine'));
    await tester.scrollUntilVisible(auto, 200);
    await tester.pumpAndSettle();
    await tester.tap(auto);
    await tester.pumpAndSettle();
    expect(client.auto.enabled, isTrue);
    expect(client.auto.sources, isNot(contains('mic')));

    final save = find.text('Save Video to Photos');
    await tester.scrollUntilVisible(save, 200);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(client.exported, ['camera']);
    expect(phone.video, endsWith('morning.mp4'));
    expect(find.text('Saved the combined video to Photos.'), findsOneWidget);
    expect(client.played, contains('combined.mp4'));
  });

  testWidgets('delete removes a finished folder after confirm', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _FakeClient([
      _folder(name: 'morning', created: '2026-01-01', updated: '2026-01-02'),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: RecordingsScreen(client: client)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-morning')));
    await tester.pumpAndSettle();
    expect(find.text('Delete morning and every file in it?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete')));
    await tester.pumpAndSettle();
    expect(client.deleted, ['morning']);
    expect(find.text('morning'), findsNothing);
  });

  testWidgets('plays, mutes, and scrubs the inline recording', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = _FakeClient([
      _folder(name: 'morning', created: '2026-01-01', updated: '2026-01-02'),
    ])..frameCount = 80;
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: RecordingsScreen(client: client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('play-pause')));
    await tester.pumpAndSettle();

    String clock() =>
        tester.widget<Text>(find.byKey(const Key('playback-time'))).data!;
    Color? playColor() => tester
        .widget<PixelIcon>(
          find.descendant(
            of: find.byKey(const Key('play-pause')),
            matching: find.byType(PixelIcon),
          ),
        )
        .color;
    Uint8List shown() =>
        (tester
                    .widget<Image>(
                      find.descendant(
                        of: find.byType(RecordingPlayer),
                        matching: find.byType(Image),
                      ),
                    )
                    .image
                as MemoryImage)
            .bytes;

    expect(clock(), '0:00 / 0:10');
    expect(playColor(), Pixel.green);
    await tester.tap(find.byKey(const Key('play-pause')));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(playColor(), Pixel.orange);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(clock(), '0:01 / 0:10');

    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(find.byTooltip('Unmute'), findsOneWidget);
    await tester.tap(find.byTooltip('Unmute'));
    await tester.pump();
    expect(find.byTooltip('Mute'), findsOneWidget);

    await tester.tap(find.byKey(const Key('play-pause')));
    await tester.pump();
    expect(playColor(), Pixel.green);

    final before = shown();
    final picture = tester.getRect(find.byKey(const Key('player-picture')));
    final bar = tester.getRect(find.byKey(const Key('scrub-bar')));
    expect(bar.top, greaterThanOrEqualTo(picture.bottom));
    expect(bar.height, lessThanOrEqualTo(48));
    expect(find.byKey(const Key('scrub-overlay')), findsNothing);
    for (final key in ['play-pause', 'playback-time', 'mute']) {
      final rect = tester.getRect(find.byKey(Key(key)));
      expect((rect.center.dy - bar.center.dy).abs(), lessThan(2), reason: key);
    }
    final drag = await tester.startGesture(
      Offset(bar.left + 10, bar.center.dy),
    );
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();
    await drag.moveTo(Offset(bar.right - 12, bar.center.dy));
    await tester.pump();
    expect(identical(shown(), before), isFalse);
    await tester.ensureVisible(find.byKey(const Key('scrub-bar')));
    await tester.pump();
    final scrubbed = tester.widget<Slider>(find.byKey(const Key('scrub-bar')));
    expect(scrubbed.value, greaterThan(5));
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('opens every kind of file and goes back to the folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final folder = RecordingFolder(
      name: 'morning',
      created: '2026-01-01',
      updated: '2026-01-02',
      mainStill: 'main_camera_still.jpg',
      files: [
        RecordingFile(name: 'main_camera.avi', kind: 'video', size: 10),
        RecordingFile(name: 'game_display.avi', kind: 'video', size: 10),
        RecordingFile(name: 'combined.mp4', kind: 'video', size: 10),
        RecordingFile(name: 'microphone.wav', kind: 'audio', size: 10),
        RecordingFile(name: 'main_camera_still.jpg', kind: 'still', size: 10),
        RecordingFile(name: 'recording.json', kind: 'meta', size: 10),
        RecordingFile(name: 'machine_logs.jsonl', kind: 'logs', size: 10),
        RecordingFile(name: 'notes.txt', kind: 'logs', size: 10),
      ],
    );
    Uint8List text(String value) => Uint8List.fromList(utf8.encode(value));
    final client = _FakeClient([folder])
      ..contents.addAll({
        'main_camera_still.jpg': _jpeg,
        'recording.json': text('{"fps":8}'),
        'machine_logs.jsonl': text(
          '{"timestamp":"2026-01-01T00:00:00+00:00","event_type":"health",'
          '"part":"camera","detail":"warm"}\n{"other":1}\n',
        ),
        'notes.txt': text('hello crow'),
      });
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: RecordingsScreen(client: client),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('morning'));
    await tester.pumpAndSettle();

    await _openFiles(tester);

    Future<void> open(String name) async {
      final tile = find.text(name);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(RecordingFileScreen), findsOneWidget);
    }

    Future<void> back({bool system = false}) async {
      if (system) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('Back to Folder'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(RecordingFileScreen), findsNothing);
      expect(find.byTooltip('Back to Folders'), findsOneWidget);
      expect(find.text('morning'), findsOneWidget);
    }

    await open('game_display.avi');
    expect(client.played.last, 'game_display.avi');
    expect(client.decoded, contains('game_display.avi'));
    expect(find.byKey(const Key('scrub-bar')), findsOneWidget);
    expect(find.byKey(const Key('mute')), findsOneWidget);
    await back();

    await open('combined.mp4');
    expect(client.played.last, 'combined.mp4');
    expect(client.decoded, contains('combined.mp4'));
    expect(find.byKey(const Key('play-pause')), findsOneWidget);
    await back(system: true);

    await open('microphone.wav');
    expect(client.played.last, 'microphone.wav');
    expect(find.text('Audio'), findsOneWidget);
    expect(find.byKey(const Key('scrub-bar')), findsOneWidget);
    await back();

    await open('main_camera_still.jpg');
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await back(system: true);

    await open('recording.json');
    expect(find.text('{\n  "fps": 8\n}'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await back();

    await open('machine_logs.jsonl');
    expect(find.text('Health'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('warm'), findsOneWidget);
    expect(find.text('{\n  "other": 1\n}'), findsOneWidget);
    await back();

    await open('notes.txt');
    expect(find.text('hello crow'), findsOneWidget);
    await back();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Recordings'), findsOneWidget);
  });

  test('finds combinable tracks under new and old names', () {
    RecordingFolder named(List<String> names) => RecordingFolder(
      name: 'x',
      created: 'a',
      updated: 'b',
      mainStill: '',
      files: [
        for (final name in names) RecordingFile(name: name, kind: '', size: 1),
      ],
    );
    expect(named(combineFiles.values.toList()).combinable, combineSources);
    expect(
      named(['camera.avi', 'screen.avi', 'mic.wav', 'speaker.wav']).combinable,
      combineSources,
    );
    expect(named(['usb_camera.avi']).combinable, isEmpty);
  });

  test('reads speaker cues and formats the clock', () {
    final cue = parseLogEntries(
      '{"cue":"start","timestamp":1767225600.5,"offset":0.25}',
    ).single;
    expect(cue.event, 'Start');
    expect(cue.time, isNotEmpty);
    expect(cue.details, 'Offset: 0.25');
    expect(formatClock(65), '1:05');
    expect(formatClock(3725), '1:02:05');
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

  testWidgets('playback advances frames on a timer that matches the fps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final folder = _folder(
      name: 'morning',
      created: '2026-01-01T00:00:00+00:00',
      updated: '2026-01-01T00:01:00+00:00',
    );
    final client = _FakeClient([folder])
      ..frameCount = 8
      ..fps = 10;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecordingPlayer(
            client: client,
            folder: 'morning',
            recording: folder,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final frame = find.byKey(const Key('playback-frame'));
    expect(frame, findsOneWidget);
    final element = tester.element(frame);
    final first = (tester.widget<Image>(frame).image as MemoryImage).bytes;
    expect(client.frames, 0);
    await tester.tap(find.byKey(const Key('play-pause')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(identical(tester.element(frame), element), isTrue);
    final later = (tester.widget<Image>(frame).image as MemoryImage).bytes;
    expect(identical(later, first), isFalse);
    expect(
      tester.widget<Slider>(find.byKey(const Key('scrub-bar'))).value,
      closeTo(0.2, 0.05),
    );
    expect(client.frames, 0);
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

  int frameCount = 1;
  double fps = 8;
  final contents = <String, Uint8List>{};
  final fetched = <String>[];
  final played = <String?>[];
  final decoded = <String?>[];
  final deleted = <String>[];

  @override
  Future<Uint8List> fetchFile(String folder, String file) async {
    files += 1;
    fetched.add(file);
    return contents[file] ?? _aviBytes(frameCount);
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
  Future<void> start({String? defaultView}) async {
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
  Future<void> deleteFolder(String folder) async {
    deleted.add(folder);
    _folders.removeWhere((item) => item.name == folder);
  }

  @override
  Future<PlaybackInfo> playback(String folder, {String? file}) async {
    played.add(file);
    final audioOnly = file?.endsWith('.wav') ?? false;
    final silentAvi = file?.toLowerCase().endsWith('.avi') ?? false;
    return PlaybackInfo(
      folder: folder,
      fps: fps,
      frameCount: audioOnly ? 0 : frameCount,
      duration: 0.1,
      sampleRate: 16000,
      channels: 1,
      sampleWidth: 2,
      videoStart: 0,
      audioStart: 0,
      hasVideo: !audioOnly,
      hasAudio: !silentAvi,
      decoded: file?.endsWith('.mp4') ?? false,
      camera: audioOnly ? null : file ?? 'main_camera.avi',
      mic: silentAvi ? null : 'microphone.wav',
      logs: 'machine_logs.jsonl',
    );
  }

  @override
  Future<Uint8List> playbackFrame(
    String folder,
    int index, {
    String? file,
  }) async {
    frames += 1;
    return _jpeg;
  }

  @override
  Future<Uint8List> playbackFrames(String folder, {String? file}) async {
    decoded.add(file);
    return _aviBytes(frameCount);
  }

  @override
  Future<Uint8List> playbackAudio(String folder, {String? file}) async =>
      _wavBytes();

  final downloaded = <String>[];
  AutoCombine auto = const AutoCombine();

  @override
  Future<CombineStatus> combine(String folder, List<String> sources) async {
    exported = sources;
    return CombineStatus(state: 'working', sources: sources);
  }

  @override
  Future<CombineStatus> combineStatus(String folder) async => exported == null
      ? const CombineStatus(state: 'none')
      : CombineStatus(state: 'done', sources: exported!, file: 'combined.mp4');

  @override
  Future<AutoCombine> autoCombine() async => auto;

  @override
  Future<AutoCombine> saveAutoCombine(AutoCombine settings) async =>
      auto = settings;

  @override
  Future<void> download(String folder, String file, File dest) async =>
      downloaded.add(file);

  @override
  Future<void> downloadCombined(String folder, File dest) async {}

  @override
  Future<Uint8List> preview(String folder, [String? file]) async {
    previews += 1;
    return _jpeg;
  }

  @override
  void close() {}
}

class _FakePhone extends PhoneExport {
  int shared = 0;
  String? video;

  @override
  Future<Directory> workspace(String folder) async => _FakeDirectory();

  @override
  Future<void> saveFiles(List<File> files, {Rect? origin}) async =>
      shared = files.length;

  @override
  Future<void> saveVideo(File file) async => video = file.path;
}

class _FakeDirectory extends Fake implements Directory {
  @override
  String get path => 'exports';

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async => this;
}

Uint8List _aviBytes([int count = 1]) {
  final size = ByteData(4)..setUint32(0, _jpeg.length, Endian.little);
  return Uint8List.fromList([
    ...'movi'.codeUnits,
    for (var i = 0; i < count; i++) ...[
      ...'00dc'.codeUnits,
      ...size.buffer.asUint8List(),
      ..._jpeg,
      if (_jpeg.length.isOdd) 0,
    ],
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

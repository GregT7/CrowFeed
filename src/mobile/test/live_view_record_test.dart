import 'dart:typed_data';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:crowfeed/recordings/recordings_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    AppCache.instance = AppCache();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('live view Record starts and stops the machine recorder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _FakeClient();
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          client: client,
          loadCameras: (_) async => const CameraList(
            cameras: [MachineCamera(id: 'csi', name: 'CSI')],
            main: 'csi',
          ),
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Record'), findsNothing);

    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Record'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);

    await tester.tap(find.byTooltip('Record'));
    await tester.pumpAndSettle();
    expect(client.started, isTrue);
    expect(client.view, 'display');
    expect(client.recording, isTrue);
    expect(find.byTooltip('Stop Recording'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop Recording'));
    await tester.pumpAndSettle();
    expect(client.recording, isFalse);
    expect(find.byTooltip('Record'), findsOneWidget);
  });

  testWidgets('live view Record matches a recording already in progress', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _FakeClient()..recording = true;
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          client: client,
          loadCameras: (_) async => const CameraList(
            cameras: [MachineCamera(id: 'csi', name: 'CSI')],
            main: 'csi',
          ),
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Stop Recording'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop Recording'));
    await tester.pumpAndSettle();
    expect(client.recording, isFalse);
    expect(find.byTooltip('Record'), findsOneWidget);
  });
}

class _FakeClient extends RecordingsClient {
  _FakeClient() : super(Uri.parse('http://127.0.0.1:9'));

  bool recording = false;
  bool started = false;

  @override
  Future<RecordingList> list() async {
    return RecordingList(
      recording: recording,
      current: recording ? 'live' : null,
      folders: const [],
    );
  }

  String? view;

  @override
  Future<void> start({String? defaultView}) async {
    view = defaultView;
    started = true;
    recording = true;
  }

  @override
  Future<void> stop() async {
    recording = false;
  }

  @override
  Future<Uint8List> preview(String folder, [String? file]) async =>
      Uint8List(0);

  @override
  void close() {}
}

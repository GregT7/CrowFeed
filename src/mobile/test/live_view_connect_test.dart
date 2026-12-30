import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/discover.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:crowfeed/live_view/machine_address.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _views = CameraList(
  cameras: [MachineCamera(id: 'csi', name: 'CSI')],
  main: 'csi',
);

void main() {
  setUp(() {
    AppCache.instance = AppCache();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<void> open(
    WidgetTester tester, {
    required Future<CameraList> Function(Uri machine) loadCameras,
    Future<String?> Function()? findMachine,
  }) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          loadCameras: loadCameras,
          findMachine: findMachine ?? () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('auto-connect uses the saved address', (tester) async {
    await saveMachineAddress('10.0.0.5');
    final seen = <String>[];
    await open(
      tester,
      loadCameras: (machine) async {
        seen.add(machine.host);
        return _views;
      },
      findMachine: () async => '10.0.0.9',
    );
    expect(seen, ['10.0.0.5']);
    expect(find.byTooltip('Feed Now'), findsOneWidget);
  });

  testWidgets('auto-connect uses a discovered address when none is saved', (
    tester,
  ) async {
    final seen = <String>[];
    await open(
      tester,
      loadCameras: (machine) async {
        seen.add(machine.host);
        return _views;
      },
      findMachine: () async => '10.0.0.9',
    );
    expect(seen, ['10.0.0.9']);
    expect(find.byTooltip('Feed Now'), findsOneWidget);
  });

  testWidgets('Try Again repeats the automatic search only', (tester) async {
    var finds = 0;
    final seen = <String>[];
    await open(
      tester,
      loadCameras: (machine) async {
        seen.add(machine.host);
        if (machine.host == '10.0.0.8') return _views;
        throw Exception('down');
      },
      findMachine: () async {
        finds++;
        return finds == 1 ? null : '10.0.0.8';
      },
    );
    expect(find.byKey(const Key('try-again')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10.0.0.77');
    await tester.tap(find.byKey(const Key('try-again')));
    await tester.pumpAndSettle();
    expect(seen, ['10.0.0.8']);
    expect(find.byTooltip('Feed Now'), findsOneWidget);
  });

  testWidgets('manual Connect is the only path that uses a typed address', (
    tester,
  ) async {
    final seen = <String>[];
    await open(
      tester,
      loadCameras: (machine) async {
        seen.add(machine.host);
        return _views;
      },
    );
    expect(find.byKey(const Key('try-again')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.pumpAndSettle();
    expect(seen, isEmpty);
    expect(find.text('Connect'), findsOneWidget);

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(seen, ['10.0.0.5']);
    expect(find.byTooltip('Feed Now'), findsOneWidget);
  });

  test('discover returns the first host that answers', () async {
    final found = await discoverLocalMachine(
      localHosts: () async => ['192.168.1.20'],
      probe: (host) async => host == '192.168.1.44',
    );
    expect(found, '192.168.1.44');
  });
}

import 'dart:async';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/format.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:crowfeed/logs/logs_client.dart';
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

  testWidgets('Live logs overlay shows session stats after two Feed Now drops', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final logs = _FakeLogs();
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          logsClient: logs,
          loadCameras: (_) async => const CameraList(
            cameras: [MachineCamera(id: 'csi', name: 'CSI')],
            main: 'csi',
          ),
          feedNow: (_, drops) async {
            logs.drops.addAll(drops.keys);
          },
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show Logs'), findsOneWidget);
    expect(find.byKey(const Key('live-logs')), findsNothing);

    await tester.tap(find.byTooltip('Show Logs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('live-logs')), findsOneWidget);
    expect(find.text('Session 3'), findsOneWidget);
    expect(find.text('Session Time: 1 min 15 sec'), findsOneWidget);
    expect(find.text('Feed Now: 0 food items'), findsOneWidget);

    logs.push();
    await tester.pump();
    await tester.pump();
    expect(find.text(formatTimestamp(_time)), findsOneWidget);
    expect(find.byIcon(Icons.videocam), findsOneWidget);

    await tester.tap(find.text('Session 3'));
    await tester.pump();
    expect(find.byKey(const Key('live-logs')), findsOneWidget);
    await tester.tapAt(const Offset(8, 300));
    await tester.pump();
    expect(find.byKey(const Key('live-logs')), findsNothing);

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 3));

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('feed-peanuts')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('feed-grapes')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(logs.drops, ['peanuts', 'grapes']);
    await tester.tap(find.byTooltip('Show Logs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Feed Now: 2 food items'), findsOneWidget);
    for (final food in ['peanuts', 'grapes']) {
      expect(
        find.descendant(
          of: find.byKey(Key('fed-$food')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    }

    await tester.tap(find.byTooltip('Close Logs'));
    await tester.pump();
    expect(find.byKey(const Key('live-logs')), findsNothing);
  });
}

const _time = '2026-12-30T18:00:00Z';

class _FakeLogs extends LogsClient {
  _FakeLogs();

  final drops = <String>[];
  final _events = StreamController<LogSnapshot>.broadcast();

  void push() => _events.add(
    const LogSnapshot(
      events: [
        LogEvent(
          timestamp: _time,
          eventType: 'health_check',
          details: 'OK',
          part: 'camera',
        ),
      ],
      stats: LogStats(),
    ),
  );

  @override
  Future<Map<String, dynamic>> fetchSession(Uri machine) async {
    final peanuts = drops.where((food) => food == 'peanuts').length;
    final grapes = drops.where((food) => food == 'grapes').length;
    return {
      'ok': true,
      'session_number': 3,
      'session_seconds': 75,
      'feed_now_total': drops.length,
      'feed_now_by_food': {
        'peanuts': peanuts,
        'blueberries': 0,
        'grapes': grapes,
        'mealworms': 0,
      },
    };
  }

  @override
  Stream<LogSnapshot> watchLogs(Uri machine, LogQuery query) {
    return _events.stream;
  }

  @override
  void close() {
    _events.close();
  }
}

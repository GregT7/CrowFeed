import 'dart:async';

import 'package:crowfeed/logs/logs_client.dart';
import 'package:crowfeed/logs/logs_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class FakeLogsClient extends LogsClient {
  FakeLogsClient() : super();

  LogQuery? lastQuery;
  final _live = StreamController<LogSnapshot>.broadcast();
  List<LogEvent> events = [
    LogEvent.fromJson({
      'timestamp': '2026-12-29T00:00:00+00:00',
      'event_type': 'round_win',
      'foods_dispensed': ['peanuts'],
      'extras': {'rolls_left': 9},
    }),
    LogEvent.fromJson({
      'timestamp': '2026-12-29T00:01:00+00:00',
      'event_type': 'round_lose',
      'foods_dispensed': [],
      'extras': {'rolls_left': 8},
    }),
    LogEvent.fromJson({
      'timestamp': '2026-12-29T00:02:00+00:00',
      'event_type': 'health_check',
      'part': 'camera',
      'detail': 'JPEG frame',
    }),
    LogEvent.fromJson({
      'timestamp': '2026-12-29T00:03:00+00:00',
      'event_type': 'health_check',
      'part': 'mic',
      'detail': 'PCM samples',
    }),
  ];
  LogStats stats = const LogStats(
    temperatureC: 42.0,
    freeMemoryBytes: 256 * 1024 * 1024,
    timestamp: '2026-12-29T00:00:00+00:00',
  );

  List<LogEvent> _filtered(LogQuery query) {
    return [
      for (final event in events)
        if ((query.eventType.isEmpty || event.eventType == query.eventType) &&
            (query.part.isEmpty || event.part == query.part))
          event,
    ];
  }

  LogSnapshot snapshotFor(LogQuery query) =>
      LogSnapshot(events: _filtered(query), stats: stats);

  void pushLive() {
    if (!_live.isClosed) {
      _live.add(snapshotFor(lastQuery ?? const LogQuery()));
    }
  }

  @override
  Future<List<LogEvent>> fetchLogs(Uri machine, LogQuery query) async {
    lastQuery = query;
    return _filtered(query);
  }

  @override
  Future<LogStats> fetchStats(Uri machine) async => stats;

  @override
  Future<LogSnapshot> fetchSnapshot(Uri machine, LogQuery query) async {
    lastQuery = query;
    return snapshotFor(query);
  }

  @override
  Stream<LogSnapshot> watchLogs(Uri machine, LogQuery query) {
    lastQuery = query;
    return Stream<LogSnapshot>.multi((listener) {
      listener.add(snapshotFor(query));
      final sub = _live.stream.listen(
        (_) => listener.add(snapshotFor(query)),
        onError: listener.addError,
        onDone: listener.close,
      );
      listener.onCancel = sub.cancel;
    });
  }

  @override
  void close() {
    _live.close();
    super.close();
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('parses machine log payloads', () {
    final event = LogEvent.fromJson({
      'timestamp': 't',
      'event_type': 'dispense',
      'foods_dispensed': ['grapes'],
      'extras': {'rolls_left': 3},
    });
    expect(event.summary, contains('dispense'));
    expect(event.summary, contains('grapes'));
    final health = LogEvent.fromJson({
      'timestamp': 't',
      'event_type': 'health_check',
      'part': 'servo',
      'detail': 'servo ready',
    });
    expect(health.summary, contains('health_check'));
    expect(health.summary, contains('servo'));
    expect(health.summary, contains('servo ready'));
    final stats = LogStats.fromJson({
      'temperature_c': 42.0,
      'free_memory_bytes': 1048576,
    });
    expect(stats.temperatureLabel, '42.0 °C');
    expect(stats.memoryLabel, '1 MB free');
    final snapshot = snapshotFromSse(
      'data: {"ok":true,"temperature_c":41.0,"free_memory_bytes":2048,'
      '"events":[{"timestamp":"t","event_type":"round_win","foods_dispensed":["peanuts"]}]}',
    );
    expect(snapshot?.stats.temperatureC, 41.0);
    expect(snapshot?.events.single.eventType, 'round_win');
  });

  testWidgets('logs screen shows stats, filters, and events', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LogsScreen(
          client: client,
          loadAddress: () async => '10.0.0.5',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Logs'), findsOneWidget);
    expect(find.text('Temperature: 42.0 °C'), findsOneWidget);
    expect(find.text('Memory: 256 MB free'), findsOneWidget);
    expect(find.textContaining('round_win'), findsWidgets);
    expect(find.text('Apply filters'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('round_lose').last);
    await tester.pumpAndSettle();
    expect(client.lastQuery?.eventType, 'round_lose');
    expect(find.textContaining('round_lose'), findsWidgets);
    expect(find.textContaining('round_win ·'), findsNothing);
  });

  testWidgets('logs screen shows new live events and stats', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LogsScreen(
          client: client,
          loadAddress: () async => '10.0.0.5',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('dispense'), findsNothing);

    client.events = [
      LogEvent.fromJson({
        'timestamp': '2026-12-29T00:02:00+00:00',
        'event_type': 'dispense',
        'foods_dispensed': ['grapes'],
        'extras': {'rolls_left': 7},
      }),
      ...client.events,
    ];
    client.stats = const LogStats(
      temperatureC: 43.5,
      freeMemoryBytes: 128 * 1024 * 1024,
      timestamp: '2026-12-29T00:02:00+00:00',
    );
    client.pushLive();
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('dispense'), findsWidgets);
    expect(find.text('Temperature: 43.5 °C'), findsOneWidget);
    expect(find.text('Memory: 128 MB free'), findsOneWidget);
    expect(find.text('Apply filters'), findsOneWidget);
  });

  testWidgets('logs screen shows events and a part filter', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LogsScreen(
          client: client,
          loadAddress: () async => '10.0.0.5',
          partFilter: 'camera',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Logs'), findsOneWidget);
    expect(find.text('Part: camera'), findsOneWidget);
    expect(client.lastQuery?.part, 'camera');
    expect(find.textContaining('JPEG frame'), findsOneWidget);
    expect(find.textContaining('PCM samples'), findsNothing);
  });
}

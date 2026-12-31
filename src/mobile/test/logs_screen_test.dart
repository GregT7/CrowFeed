import 'dart:async';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/logs/logs_client.dart';
import 'package:crowfeed/logs/logs_screen.dart';
import 'package:crowfeed/theme.dart';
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
      'detail': 'camera working',
    }),
    LogEvent.fromJson({
      'timestamp': '2026-12-29T00:03:00+00:00',
      'event_type': 'health_check',
      'part': 'mic',
      'detail': 'mic working',
    }),
  ];
  LogStats stats = const LogStats(
    isPi: true,
    wifi: 'CrowFeed',
    ip: '10.42.0.1',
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
    AppCache.instance = AppCache();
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
    expect(event.part, 'servo');
    expect(event.details, contains('Grapes'));
    final health = LogEvent.fromJson({
      'timestamp': 't',
      'event_type': 'health_check',
      'part': 'servo',
      'detail': 'servo ready',
    });
    expect(health.eventType, 'health_check');
    expect(health.part, 'servo');
    expect(health.details, contains('servo ready'));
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
        home: LogsScreen(client: client, loadAddress: () async => '10.0.0.5'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Logs'), findsOneWidget);
    expect(
      {
        for (final stat in tester.widgetList<PixelStat>(find.byType(PixelStat)))
          stat.label: stat.value,
      },
      {
        'Temperature': '42.0 °C',
        'Memory': '256 MB free',
        'Wi-Fi': 'CrowFeed',
        'IP Address': '10.42.0.1',
      },
    );
    expect(find.text('Round Win'), findsOneWidget);
    expect(find.text('Apply Filters'), findsOneWidget);

    await tester.tap(find.byType(PixelDropdown<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Round Lose').last);
    await tester.pumpAndSettle();
    expect(client.lastQuery?.eventType, 'round_lose');
    expect(find.text('Round Lose'), findsWidgets);
    expect(find.text('Round Win'), findsNothing);

    await tester.tap(find.byType(PixelDropdown<String>).last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.monitor), findsWidgets);
    expect(find.byIcon(Icons.precision_manufacturing), findsWidgets);
  });

  testWidgets('logs screen shows new live events and stats', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LogsScreen(client: client, loadAddress: () async => '10.0.0.5'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dispense'), findsNothing);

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
      isPi: true,
      temperatureC: 43.5,
      freeMemoryBytes: 128 * 1024 * 1024,
      timestamp: '2026-12-29T00:02:00+00:00',
    );
    client.pushLive();
    await tester.pump();
    await tester.pump();

    expect(find.text('Dispense'), findsWidgets);
    expect(find.textContaining('Route:'), findsNothing);
    expect(find.text('43.5 °C'), findsOneWidget);
    expect(find.text('128 MB free'), findsOneWidget);
    expect(find.text('Apply Filters'), findsOneWidget);

    client.stats = const LogStats(temperatureC: 42.0);
    client.pushLive();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('pi-stats')), findsNothing);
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
    expect(find.text('Camera').first, findsOneWidget);
    expect(client.lastQuery?.part, 'camera');
    expect(find.textContaining('camera working'), findsOneWidget);
    expect(find.textContaining('mic working'), findsNothing);
  });

  testWidgets('logs filters start empty and pick a time range', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LogsScreen(client: client, loadAddress: () async => '10.0.0.5'),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.lastQuery?.limit, '50');
    for (final header in ['Time', 'Event', 'Part', 'Details']) {
      expect(find.text(header), findsOneWidget);
    }
    expect(find.text('Search Event, Part, Details'), findsOneWidget);

    await tester.tap(find.text('Any Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Between').last);
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Pick Date and Time').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    expect(client.lastQuery?.since, endsWith('Z'));
    expect(client.lastQuery?.until, endsWith('Z'));
  });
}

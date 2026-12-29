import 'package:crowfeed/logs/logs_client.dart';
import 'package:crowfeed/logs/logs_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class FakeLogsClient extends LogsClient {
  FakeLogsClient() : super();

  LogQuery? lastQuery;

  @override
  Future<List<LogEvent>> fetchLogs(Uri machine, LogQuery query) async {
    lastQuery = query;
    final events = [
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
    ];
    return [
      for (final event in events)
        if (query.eventType.isEmpty || event.eventType == query.eventType) event,
    ];
  }

  @override
  Future<LogStats> fetchStats(Uri machine) async {
    return const LogStats(
      temperatureC: 42.0,
      freeMemoryBytes: 256 * 1024 * 1024,
      timestamp: '2026-12-29T00:00:00+00:00',
    );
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
    final stats = LogStats.fromJson({
      'temperature_c': 42.0,
      'free_memory_bytes': 1048576,
    });
    expect(stats.temperatureLabel, '42.0 °C');
    expect(stats.memoryLabel, '1 MB free');
  });

  testWidgets('logs screen shows stats, filters, and events', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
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
}

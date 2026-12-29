import 'package:crowfeed/logs/logs_client.dart';
import 'package:crowfeed/logs/logs_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class FakeLogsClient extends LogsClient {
  FakeLogsClient() : super();

  String lastPart = '';

  @override
  Future<List<LogEvent>> fetchLogs(Uri machine, {String part = ''}) async {
    lastPart = part;
    final events = [
      LogEvent.fromJson({
        'timestamp': '2026-12-29T00:00:00+00:00',
        'event_type': 'health_check',
        'part': 'camera',
        'detail': 'JPEG frame',
      }),
      LogEvent.fromJson({
        'timestamp': '2026-12-29T00:01:00+00:00',
        'event_type': 'health_check',
        'part': 'mic',
        'detail': 'PCM samples',
      }),
    ];
    return [
      for (final event in events)
        if (part.isEmpty || event.part == part) event,
    ];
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
      'event_type': 'health_check',
      'part': 'servo',
      'detail': 'servo ready',
    });
    expect(event.summary, contains('health_check'));
    expect(event.summary, contains('servo'));
    expect(event.summary, contains('servo ready'));
  });

  testWidgets('logs screen shows events and a part filter', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = FakeLogsClient();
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
    expect(client.lastPart, 'camera');
    expect(find.textContaining('JPEG frame'), findsOneWidget);
    expect(find.textContaining('PCM samples'), findsNothing);
  });
}

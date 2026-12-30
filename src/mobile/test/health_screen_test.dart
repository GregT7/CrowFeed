import 'package:crowfeed/cache.dart';
import 'package:crowfeed/health/health_screen.dart';
import 'package:crowfeed/health/parts_health.dart';
import 'package:crowfeed/live_view/machine_address.dart';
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

  Future<void> openHealth(
    WidgetTester tester, {
    Future<PartsReport> Function(Uri machine)? loadParts,
  }) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HealthScreen(loadParts: loadParts)),
    );
    await tester.pumpAndSettle();
  }

  test('reads each part name, ok flag, and detail', () {
    final report = PartsReport.fromJson({
      'ok': false,
      'parts': [
        {'name': 'display', 'ok': true, 'detail': 'screen open'},
        {'name': 'camera', 'ok': false, 'detail': 'no JPEG'},
      ],
    });
    expect(report.ok, isFalse);
    expect(report.parts, hasLength(2));
    expect(report.parts.first.name, 'display');
    expect(report.parts.first.ok, isTrue);
    expect(report.parts.last.detail, 'no JPEG');
  });

  testWidgets('asks for the live-view machine address', (tester) async {
    await openHealth(tester);
    expect(find.widgetWithText(AppBar, 'Health'), findsOneWidget);
    expect(
      find.text('Connect to the machine on the Live tab first.'),
      findsOneWidget,
    );
    expect(find.text('Not built yet'), findsNothing);
  });

  testWidgets('shows a green check or red X, detail, and refresh to rerun', (
    tester,
  ) async {
    await saveMachineAddress('10.0.0.5');
    var calls = 0;
    await openHealth(
      tester,
      loadParts: (machine) async {
        calls += 1;
        expect(machine.host, '10.0.0.5');
        expect(machine.port, 5000);
        if (calls == 1) {
          return const PartsReport(
            ok: false,
            parts: [
              PartHealth(name: 'display', ok: true, detail: 'screen open'),
              PartHealth(name: 'servo', ok: false, detail: 'busy'),
            ],
          );
        }
        return const PartsReport(
          ok: true,
          parts: [
            PartHealth(name: 'display', ok: true, detail: 'screen open'),
            PartHealth(name: 'servo', ok: true, detail: 'servo ready'),
          ],
        );
      },
    );

    expect(find.text('Display'), findsOneWidget);
    expect(find.text('screen open'), findsOneWidget);
    expect(find.text('Servo'), findsOneWidget);
    expect(find.text('busy'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsOneWidget);
    expect(find.byIcon(Icons.monitor), findsOneWidget);
    expect(find.byIcon(Icons.precision_manufacturing), findsOneWidget);

    await tester.tap(find.byTooltip('Run the Health Check Again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('servo ready'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
    expect(find.byIcon(Icons.cancel), findsNothing);
  });

  testWidgets('tapping a health icon filters logs for that part', (
    tester,
  ) async {
    await saveMachineAddress('10.0.0.5');
    String? filtered;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HealthScreen(
          loadParts: (machine) async {
            return const PartsReport(
              ok: true,
              parts: [
                PartHealth(name: 'camera', ok: true, detail: 'camera working'),
                PartHealth(name: 'mic', ok: true, detail: 'mic working'),
              ],
            );
          },
          onFilterLogs: (part) => filtered = part,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tap a part to see its logs.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('health-camera')));
    await tester.pumpAndSettle();
    expect(filtered, 'camera');
  });
}

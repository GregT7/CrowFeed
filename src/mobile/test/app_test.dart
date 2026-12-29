import 'package:crowfeed/app.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  /// Opens the app on a small phone, so text that does not fit fails the test.
  Future<void> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const CrowFeedApp());
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String tab) async {
    await tester.tap(find.widgetWithText(NavigationDestination, tab));
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the live view and reaches every screen', (
    tester,
  ) async {
    await openApp(tester);
    expect(find.widgetWithText(AppBar, 'Live view'), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);

    await openTab(tester, 'Recordings');
    expect(find.widgetWithText(AppBar, 'Recordings'), findsOneWidget);
    expect(find.text('Start recording'), findsOneWidget);

    await openTab(tester, 'Logs');
    expect(find.widgetWithText(AppBar, 'Logs'), findsOneWidget);
    expect(find.text('Not built yet'), findsNothing);
    expect(find.text('Temperature: —'), findsOneWidget);
    expect(find.text('Apply filters'), findsOneWidget);

    await openTab(tester, 'Health');
    expect(find.widgetWithText(AppBar, 'Health'), findsOneWidget);
    expect(
      find.text('Set the machine address on Live view first.'),
      findsOneWidget,
    );

    await openTab(tester, 'Settings');
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(
      find.text(
        'No machine address is saved. Enter it on the Live view first.',
      ),
      findsOneWidget,
    );
    expect(find.text('Wi-Fi password'), findsOneWidget);
    expect(find.text('SSH private key'), findsOneWidget);

    await openTab(tester, 'Live');
    expect(find.widgetWithText(AppBar, 'Live view'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
  });

  testWidgets('dummy live view shows a picture without the machine', (
    tester,
  ) async {
    await openApp(tester);
    await tester.tap(find.text('Show dummy live view'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsOneWidget);
  });

  testWidgets('live view asks for an address it can use', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an address like 192.168.1.20'), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);
  });

  testWidgets('live view retries, stops, and remembers the address', (
    tester,
  ) async {
    await openApp(tester);
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Watch'));
    // Widget tests answer every request with an error, like a wrong address.
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach the machine"), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach the machine"), findsOneWidget);

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsOneWidget);

    // Leaving the screen and coming back starts it afresh.
    await openTab(tester, 'Logs');
    await openTab(tester, 'Live');
    expect(find.widgetWithText(TextField, '10.0.0.5'), findsOneWidget);
  });

  testWidgets('live view lets the operator pick the main camera', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          loadCameras: (_) async => const CameraList(
            cameras: [
              MachineCamera(id: 'csi', name: 'CSI camera'),
              MachineCamera(id: 'usb', name: 'USB camera'),
            ],
            main: 'csi',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();

    expect(find.text('Main view'), findsOneWidget);
    expect(find.text('CSI camera'), findsOneWidget);

    await tester.tap(find.text('CSI camera'));
    await tester.pumpAndSettle();
    expect(find.text('USB camera'), findsOneWidget);
    await tester.tap(find.text('USB camera').last);
    await tester.pumpAndSettle();
    expect(find.text('USB camera'), findsWidgets);

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.text('Watch'), findsOneWidget);
  });
}

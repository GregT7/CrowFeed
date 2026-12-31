import 'package:crowfeed/app.dart';
import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:crowfeed/live_view/machine_address.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Future<CameraList> _views(Uri _) async => const CameraList(
  cameras: [
    MachineCamera(id: 'csi', name: 'CSI camera'),
    MachineCamera(id: 'usb', name: 'USB camera'),
    MachineCamera(id: 'display', name: 'Game Display'),
  ],
  main: 'csi',
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    AppCache.instance = AppCache();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Opens the app on a small phone, so text that does not fit fails the test.
  Future<void> openApp(WidgetTester tester) async {
    phone(tester);
    await tester.pumpWidget(const CrowFeedApp());
    await tester.pumpAndSettle();
  }

  Future<void> openLive(WidgetTester tester, [LiveConnection? link]) async {
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          loadCameras: _views,
          connection: link,
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> connect(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
  }

  String current(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('current-view'))).data!;

  Future<void> openTab(WidgetTester tester, String tab) async {
    await tester.tap(find.byKey(Key('tab-$tab')));
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the live view and reaches every screen', (
    tester,
  ) async {
    await openApp(tester);
    expect(find.widgetWithText(AppBar, 'Live View'), findsOneWidget);
    final bar = tester.getRect(find.byType(PixelTabBar));
    expect(bar.bottom, 640);
    expect(find.text('Machine IP Address'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.textContaining('dummy'), findsNothing);

    await openTab(tester, 'Recordings');
    expect(find.widgetWithText(AppBar, 'Recordings'), findsOneWidget);
    expect(find.textContaining('Start'), findsNothing);

    await openTab(tester, 'Logs');
    expect(find.widgetWithText(AppBar, 'Logs'), findsOneWidget);
    expect(find.byKey(const Key('pi-stats')), findsNothing);
    expect(find.text('Apply Filters'), findsOneWidget);

    await openTab(tester, 'Days');
    expect(find.widgetWithText(AppBar, 'Days'), findsOneWidget);
    expect(find.textContaining('Days Fed:'), findsOneWidget);

    await openTab(tester, 'Health');
    expect(find.widgetWithText(AppBar, 'Health'), findsOneWidget);
    expect(
      find.text('Connect to the machine on the Live tab first.'),
      findsOneWidget,
    );

    await openTab(tester, 'Settings');
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(find.text('Wi-Fi Password'), findsOneWidget);
    expect(find.text('SSH Private Key'), findsOneWidget);

    await openTab(tester, 'Live');
    expect(find.widgetWithText(AppBar, 'Live View'), findsOneWidget);
    expect(tester.widget<PixelTabBar>(find.byType(PixelTabBar)).tabs, hasLength(6));
  });

  testWidgets('live view asks for an address it can use', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an address like 192.168.1.20'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('live view stays on connect when the machine is unreachable', (
    tester,
  ) async {
    await openApp(tester);
    await connect(tester);
    expect(find.textContaining("Can't reach the machine"), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(await loadMachineAddress(), '');
  });

  testWidgets('connecting opens Main View and back returns', (tester) async {
    final link = LiveConnection();
    await openLive(tester, link);
    await connect(tester);
    expect(find.text('Main View'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(current(tester), 'Game Display');
    expect(await loadMachineAddress(), '10.0.0.5');

    await tester.pumpWidget(const SizedBox());
    await openLive(tester, link);
    expect(find.text('Main View'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '10.0.0.5'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await openLive(tester, link);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('a saved address reconnects on launch', (tester) async {
    await saveMachineAddress('10.0.0.5');
    await saveDefaultView('usb');
    await openLive(tester);
    expect(current(tester), 'Second Camera');
  });

  testWidgets('the view picker lists the other views', (tester) async {
    await openLive(tester);
    await connect(tester);

    await tester.tap(find.byTooltip('Change View'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('view-display')), findsNothing);
    expect(find.byKey(const Key('view-csi')), findsOneWidget);
    expect(find.byKey(const Key('view-usb')), findsOneWidget);

    await tester.tapAt(const Offset(4, 80));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('view-picker')), findsNothing);
    expect(current(tester), 'Game Display');

    await tester.tap(find.byTooltip('Change View'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('view-usb')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('view-picker')), findsNothing);
    expect(current(tester), 'Second Camera');
  });

  testWidgets('swiping hides and shows the live controls', (tester) async {
    final link = LiveConnection();
    await openLive(tester, link);
    await connect(tester);
    final surface = find.byKey(const Key('live-surface'));
    await tester.drag(surface, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(link.controlsHidden, isTrue);
    await tester.drag(surface, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(link.controlsHidden, isFalse);
  });
}

import 'package:crowfeed/app.dart';
import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/machine_address.dart';
import 'package:crowfeed/settings/machine_settings.dart';
import 'package:crowfeed/settings/operator_store.dart';
import 'package:crowfeed/settings/settings_screen.dart';
import 'package:crowfeed/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    AppCache.instance = AppCache();
  });

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const CrowFeedApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-Settings')));
    await tester.pumpAndSettle();
  }

  Finder fieldLabeled(String label) {
    return find.ancestor(
      of: find.text(label),
      matching: find.byType(TextField),
    );
  }

  testWidgets('settings stores the Wi-Fi password and SSH private key', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(find.text('Wi-Fi Password'), findsOneWidget);
    expect(find.text('SSH Private Key'), findsOneWidget);

    await tester.enterText(fieldLabeled('Wi-Fi Name'), 'CrowFeed');
    await tester.enterText(fieldLabeled('Wi-Fi Password'), 'phone-pass');
    await tester.enterText(
      fieldLabeled('SSH Private Key'),
      'TEST-KEY-NOT-REAL',
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('save-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Settings saved.'), findsOneWidget);

    final saved = await loadOperatorSecrets();
    expect(saved.wifiSsid, 'CrowFeed');
    expect(saved.wifiPassword, 'phone-pass');
    expect(saved.sshPrivateKey, 'TEST-KEY-NOT-REAL');

    await tester.pumpWidget(const SizedBox());
    await openSettings(tester);
    expect(find.widgetWithText(TextField, 'CrowFeed'), findsOneWidget);
    final password = tester.widget<TextField>(fieldLabeled('Wi-Fi Password'));
    final key = tester.widget<TextField>(fieldLabeled('SSH Private Key'));
    expect(password.controller!.text, 'phone-pass');
    expect(password.obscureText, isTrue);
    expect(key.controller!.text, 'TEST-KEY-NOT-REAL');
    expect(key.obscureText, isTrue);
  });

  testWidgets('one Save stores machine settings and the default view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveMachineAddress('10.0.0.5');
    const start = MachineSettings(
      winRate: 50,
      foods: knownFoods,
      winVertical: true,
      winHorizontal: true,
      winDiagonal: false,
      totalRewardCutoff: 20,
      rollLimit: 10,
    );
    MachineSettings? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: SettingsScreen(
          loadCameras: (_) async => const CameraList(
            cameras: [
              MachineCamera(id: 'display', name: 'Game Display'),
              MachineCamera(id: 'csi', name: 'CSI camera'),
            ],
            main: 'csi',
          ),
          loadSettings: (_) async => start,
          saveSettings: (_, settings) async => saved = settings,
          loadStock: (_) async => MachineStock(
            stock: {for (final food in knownFoods) food: 5},
            startingStock: 10,
            totalRewards: 2,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Peanuts'), findsWidgets);
    expect(find.text('Current Stock'), findsOneWidget);
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.map((slider) => slider.max), [100, 22, 20]);

    final diagonal = find.byKey(const Key('rule-diagonal'));
    await tester.ensureVisible(diagonal);
    await tester.tap(diagonal);
    await tester.pumpAndSettle();

    final rolls = find.byKey(const Key('input-Roll Limit'));
    await tester.ensureVisible(rolls);
    await tester.enterText(rolls, '30');
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('save-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Roll Limit must be from 1 to 20.'), findsOneWidget);
    expect(saved, isNull);

    await tester.enterText(rolls, '8');
    final view = find.text('Game Display');
    await tester.ensureVisible(view);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -280));
    await tester.pumpAndSettle();
    await tester.ensureVisible(view);
    await tester.pumpAndSettle();
    await tester.tap(view);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Main Camera').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('save-settings')));
    await tester.pumpAndSettle();

    expect(saved?.winDiagonal, isTrue);
    expect(saved?.rollLimit, 8);
    expect(await loadDefaultView(), 'csi');
  });

  testWidgets('machine timing, display, and mute can be saved', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveMachineAddress('10.0.0.5');
    const start = MachineSettings(
      winRate: 50,
      foods: knownFoods,
      winVertical: true,
      winHorizontal: true,
      winDiagonal: false,
      totalRewardCutoff: 20,
      rollLimit: 10,
      machine: {
        'spin_ms': 7000,
        'display_width': 1024,
        'display_height': 600,
        'debounce_ms': 50,
      },
      mute: false,
    );
    MachineSettings? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: SettingsScreen(
          loadCameras: (_) async => const CameraList(
            cameras: [
              MachineCamera(id: 'display', name: 'Game Display'),
              MachineCamera(id: 'csi', name: 'CSI camera'),
            ],
            main: 'csi',
          ),
          loadSettings: (_) async => start,
          saveSettings: (_, settings) async => saved = settings,
          loadStock: (_) async => throw Exception('no stock'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final spin = find.byKey(const Key('input-spin_ms'));
    final debounce = find.byKey(const Key('input-debounce_ms'));
    expect(tester.widget<TextField>(spin).controller!.text, '7');
    expect(tester.widget<TextField>(debounce).controller!.text, '0.05');
    await tester.ensureVisible(spin);
    await tester.enterText(spin, '100');
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('save-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Spin Time (s) must be from 0 to 30.'), findsOne);
    expect(saved, isNull);

    await tester.enterText(spin, '4');
    await tester.ensureVisible(debounce);
    await tester.enterText(debounce, '0.075');
    expect(find.byKey(const Key('input-display_width')), findsNothing);
    final resolution = find.text('1024x600');
    await tester.ensureVisible(resolution);
    await tester.pumpAndSettle();
    await tester.tap(resolution);
    await tester.pumpAndSettle();
    await tester.tap(find.text('1280x720').last);
    await tester.pumpAndSettle();
    final mute = find.byKey(const Key('mute'));
    await tester.ensureVisible(mute);
    await tester.pumpAndSettle();
    await tester.tap(mute);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('save-settings')));
    await tester.pumpAndSettle();

    expect(saved?.machine, {
      'spin_ms': 4000,
      'display_width': 1280,
      'display_height': 720,
      'debounce_ms': 75,
    });
    expect(saved?.mute, isTrue);
    expect(MachineSettings.fromJson(saved!.toJson()).machine['spin_ms'], 4000);
  });
}

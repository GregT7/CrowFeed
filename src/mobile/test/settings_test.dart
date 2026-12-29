import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/app.dart';
import 'package:crowfeed/settings/machine_settings.dart';
import 'package:crowfeed/settings/operator_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('settings JSON round-trips', () {
    const settings = MachineSettings(
      winRate: 40,
      foods: ['peanuts', 'grapes'],
      winVertical: true,
      winHorizontal: false,
      winDiagonal: true,
      totalRewardCutoff: 12,
      rollLimit: 7,
    );
    expect(MachineSettings.fromJson(settings.toJson()).foods, [
      'peanuts',
      'grapes',
    ]);
    expect(MachineSettings.fromJson(settings.toJson()).winDiagonal, isTrue);
  });

  test('reads and writes settings on the machine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var stored = <String, dynamic>{
      'win_rate': 75,
      'foods': ['peanuts', 'blueberries', 'grapes', 'mealworms'],
      'win_vertical': true,
      'win_horizontal': true,
      'win_diagonal': false,
      'total_reward_cutoff': 40,
      'roll_limit': 10,
    };
    server.listen((request) async {
      if (request.method == 'PUT') {
        stored = Map<String, dynamic>.from(
          jsonDecode(await utf8.decodeStream(request)) as Map,
        );
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(stored));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));

    final machine = Uri.parse('http://127.0.0.1:${server.port}');
    final loaded = await loadMachineSettings(machine);
    expect(loaded.winRate, 75);

    final saved = await saveMachineSettings(
      machine,
      loaded.copyWith(winRate: 10, winDiagonal: true, rollLimit: 4),
    );
    expect(saved.winRate, 10);
    expect(saved.winDiagonal, isTrue);
    expect(saved.rollLimit, 4);
  });

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const CrowFeedApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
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
    expect(find.text('Not built yet'), findsNothing);
    expect(find.text('Wi-Fi password'), findsOneWidget);
    expect(find.text('SSH private key'), findsOneWidget);

    await tester.enterText(fieldLabeled('Wi-Fi name'), 'CrowFeed');
    await tester.enterText(fieldLabeled('Wi-Fi password'), 'phone-pass');
    await tester.enterText(fieldLabeled('SSH private key'), 'TEST-KEY-NOT-REAL');
    await tester.tap(find.text('Save Wi-Fi and SSH'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved on this phone'), findsOneWidget);

    final saved = await loadOperatorSecrets();
    expect(saved.wifiSsid, 'CrowFeed');
    expect(saved.wifiPassword, 'phone-pass');
    expect(saved.sshPrivateKey, 'TEST-KEY-NOT-REAL');

    await tester.tap(find.widgetWithText(NavigationDestination, 'Live'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'CrowFeed'), findsOneWidget);
  });
}

import 'package:crowfeed/app.dart';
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

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const CrowFeedApp());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
    await tester.pumpAndSettle();
  }

  testWidgets('settings stores the Wi-Fi password and SSH private key', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(find.text('Not built yet'), findsNothing);
    expect(find.text('Wi-Fi password'), findsOneWidget);
    expect(find.text('SSH private key'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'CrowFeed');
    await tester.enterText(fields.at(1), 'phone-pass');
    await tester.enterText(fields.at(2), 'TEST-KEY-NOT-REAL');
    await tester.tap(find.text('Save'));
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

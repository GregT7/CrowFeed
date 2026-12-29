import 'package:crowfeed/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('opens on the live view and reaches every screen', (
    tester,
  ) async {
    // A small phone, so text that does not fit fails the test.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const CrowFeedApp());
    expect(find.widgetWithText(AppBar, 'Live view'), findsOneWidget);

    const titles = {
      'Recordings': 'Recordings',
      'Logs': 'Logs',
      'Health': 'Health',
      'Settings': 'Settings',
      'Live': 'Live view',
    };
    for (final MapEntry(key: tab, value: title) in titles.entries) {
      await tester.tap(find.widgetWithText(NavigationDestination, tab));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      expect(find.text('Not built yet'), findsOneWidget);
    }
    expect(find.byType(NavigationDestination), findsNWidgets(titles.length));
  });
}

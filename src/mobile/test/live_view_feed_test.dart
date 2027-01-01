import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
import 'package:crowfeed/settings/machine_settings.dart';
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

  testWidgets('Feed Now defaults to peanuts and can drop another food', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dropped = <Map<String, int>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          loadCameras: (_) async => const CameraList(
            cameras: [MachineCamera(id: 'csi', name: 'CSI')],
            main: 'csi',
          ),
          feedNow: (_, drops) async => dropped.add(Map<String, int>.from(drops)),
          loadStock: (_) async => MachineStock.fromJson({
            'stock': {'peanuts': 5, 'grapes': 10},
            'loaded': {'peanuts': 7, 'grapes': 10},
            'starting_stock': 10,
          }),
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    Rect at(String tip) => tester.getRect(find.byTooltip(tip));
    expect(at('Record').left, at('Sound').left);
    expect(at('Sound').bottom, lessThan(at('Record').top));
    expect(at('Feed Now').left, greaterThan(at('Record').right));
    expect(at('Feed Now').bottom, at('Record').bottom);
    expect(at('Show Logs').left, at('Feed Now').left);
    expect(at('Show Logs').bottom, lessThan(at('Feed Now').top));

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-picker')), findsOneWidget);
    expect(find.byKey(const Key('feed-peanuts')), findsOneWidget);
    expect(find.text('5/7'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('food-panel'))).height,
      lessThan(500),
    );

    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pumpAndSettle();
    expect(dropped, [
      {'peanuts': 1},
    ]);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.restaurant)).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-peanuts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-grapes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-plus-grapes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pumpAndSettle();
    expect(dropped, [
      {'peanuts': 1},
      {'grapes': 2},
    ]);
  });
}

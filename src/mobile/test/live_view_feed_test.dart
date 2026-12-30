import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/live_view_screen.dart';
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

    final dropped = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LiveViewScreen(
          loadCameras: (_) async => const CameraList(
            cameras: [MachineCamera(id: 'csi', name: 'CSI')],
            main: 'csi',
          ),
          feedNow: (_, food) async => dropped.add(food),
          findMachine: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10.0.0.5');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-picker')), findsOneWidget);
    expect(find.byKey(const Key('feed-peanuts')), findsOneWidget);

    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pumpAndSettle();
    expect(dropped, ['peanuts']);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.restaurant)).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Feed Now'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-grapes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-drop')));
    await tester.pumpAndSettle();
    expect(dropped, ['peanuts', 'grapes']);
  });
}

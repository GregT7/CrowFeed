import 'package:crowfeed/days/days_screen.dart';
import 'package:crowfeed/days/feed_log.dart';
import 'package:crowfeed/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  final now = DateTime(2026, 12, 30, 9, 15);

  Future<void> open(WidgetTester tester, {List<FeedLog>? seed}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var logs = [...?seed];
    var notes = <String, String>{};
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: DaysScreen(
          now: () => now,
          loadLogs: () async => logs,
          saveLogs: (next) async => logs = [...next],
          loadNotes: () async => notes,
          saveNotes: (next) async => notes = {...next},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('month stats count fed days and session marks', () {
    final logs = [
      FeedLog(id: 'a', at: DateTime(2026, 12, 2, 8), success: true),
      FeedLog(id: 'b', at: DateTime(2026, 12, 2, 18), success: false),
      FeedLog(id: 'c', at: DateTime(2026, 12, 4, 9), success: false),
    ];
    final stats = monthStats(logs, DateTime(2026, 12), now);
    expect(stats.daysFed, 2);
    expect(stats.daysSoFar, 30);
    expect(stats.successes, 1);
    expect(stats.fails, 2);
    expect(stats.attemptedPercent, 7);
    expect(stats.successPercent, 33);
    expect(stats.failPercent, 67);
    expect(dayMark(logs, DateTime(2026, 12, 2)), isTrue);
    expect(dayMark(logs, DateTime(2026, 12, 4)), isFalse);
    expect(dayMark(logs, DateTime(2026, 12, 5)), isNull);
  });

  testWidgets('calendar marks success, fail, today, and month stats', (
    tester,
  ) async {
    await open(
      tester,
      seed: [
        FeedLog(id: 'ok', at: DateTime(2026, 12, 2, 8), success: true),
        FeedLog(id: 'no', at: DateTime(2026, 12, 4, 9), success: false),
      ],
    );
    expect(find.byKey(const Key('today')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('day-2026-12-2')),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('day-2026-12-4')),
        matching: find.byIcon(Icons.cancel),
      ),
      findsOneWidget,
    );
    expect(find.text('Days Fed: 2 / 30'), findsOneWidget);
    expect(find.text('Successes: 1    Fails: 1'), findsOneWidget);
    expect(find.text('Attempted Fed: 7%'), findsOneWidget);
    expect(find.text('Success: 50%    Fail: 50%'), findsOneWidget);
  });

  testWidgets('tapping a day adds and edits a feeding log', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('day-2026-12-30')));
    await tester.pumpAndSettle();
    expect(find.text('No logs for this day.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-log')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('log-note')), 'tray peanuts');
    await tester.tap(find.byKey(const Key('save-log')));
    await tester.pumpAndSettle();
    expect(find.text('Success'), findsWidgets);
    expect(find.textContaining('tray peanuts'), findsOneWidget);
    await tester.tap(find.text('Success').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('log-fail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-log')));
    await tester.pumpAndSettle();
    expect(find.text('Fail'), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('day-2026-12-30')),
        matching: find.byIcon(Icons.cancel),
      ),
      findsOneWidget,
    );
    expect(find.text('Days Fed: 1 / 30'), findsOneWidget);
    expect(find.text('Success: 0%    Fail: 100%'), findsOneWidget);
  });

  testWidgets('month change updates the grid and stats', (tester) async {
    await open(
      tester,
      seed: [
        FeedLog(id: 'nov', at: DateTime(2026, 11, 4, 9), success: true),
      ],
    );
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('Days Fed: 0 / 30'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous Month'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.byKey(const Key('day-2026-11-4')), findsOneWidget);
    expect(find.byKey(const Key('today')), findsNothing);
    expect(find.text('Days Fed: 1 / 30'), findsOneWidget);
    await tester.tap(find.byTooltip('Next Month'));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.byKey(const Key('today')), findsOneWidget);
  });

  testWidgets('a day note saves and reloads', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var logs = <FeedLog>[];
    var notes = <String, String>{};
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: pixelTheme(),
          home: DaysScreen(
            now: () => now,
            loadLogs: () async => logs,
            saveLogs: (next) async => logs = [...next],
            loadNotes: () async => notes,
            saveNotes: (next) async => notes = {...next},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show();
    await tester.tap(find.byKey(const Key('day-2026-12-30')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('day-note')), 'first tray day');
    await tester.tap(find.byKey(const Key('save-day-note')));
    await tester.pumpAndSettle();
    expect(notes['2026-12-30'], 'first tray day');

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await show();
    await tester.tap(find.byKey(const Key('day-2026-12-30')));
    await tester.pumpAndSettle();
    expect(find.text('first tray day'), findsOneWidget);
  });

  testWidgets('logs persist on the phone', (tester) async {
    await saveFeedLogs([
      FeedLog(
        id: 'kept',
        at: DateTime(2026, 12, 30, 7),
        success: true,
        note: 'kept',
      ),
    ]);
    final loaded = await loadFeedLogs();
    expect(loaded.single.note, 'kept');
    expect(loaded.single.success, isTrue);
  });

  testWidgets('day notes persist on the phone', (tester) async {
    await saveDayNotes({'2026-12-30': 'kept note'});
    final loaded = await loadDayNotes();
    expect(loaded['2026-12-30'], 'kept note');
  });
}

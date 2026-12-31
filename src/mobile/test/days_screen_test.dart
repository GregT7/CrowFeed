import 'package:crowfeed/days/days_screen.dart';
import 'package:crowfeed/days/feed_log.dart';
import 'package:crowfeed/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    var notes = <String, List<String>>{};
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

  String stat(WidgetTester tester, String label) => tester
      .widgetList<PixelStat>(find.byType(PixelStat))
      .firstWhere((stat) => stat.label == label)
      .value;

  Color? fill(WidgetTester tester, int day) {
    final box = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(Key('day-2026-12-$day')),
            matching: find.byType(Container),
          )
          .first,
    );
    return (box.decoration as BoxDecoration).color;
  }

  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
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
    expect(stat(tester, 'Days Fed:'), '2 / 30');
    expect(stat(tester, 'Attempted Fed:'), '7%');
    expect(stat(tester, 'Successes:'), '1 (50%)');
    expect(stat(tester, 'Fails:'), '1 (50%)');
    expect(fill(tester, 29), DayColors.past);
    expect(fill(tester, 30), DayColors.today);
    expect(fill(tester, 31), DayColors.upcoming);
    await press(tester, find.byKey(const Key('day-2026-12-10')));
    await press(tester, find.byKey(const Key('close-day')));
    expect(find.byKey(const Key('day-sheet')), findsNothing);
    expect(fill(tester, 10), DayColors.selected);
  });

  testWidgets('extra saved results stay until deleted', (tester) async {
    await open(
      tester,
      seed: [
        FeedLog(id: 'a', at: DateTime(2026, 12, 2, 8), success: true),
        FeedLog(id: 'b', at: DateTime(2026, 12, 2, 18), success: false),
      ],
    );
    await press(tester, find.byKey(const Key('day-2026-12-2')));
    expect(find.byKey(const Key('log-a')), findsOneWidget);
    expect(find.byKey(const Key('log-b')), findsOneWidget);
    expect(find.byKey(const Key('add-log')), findsNothing);
    for (final id in ['a', 'b']) {
      await press(tester, find.byKey(Key('delete-log-$id')));
      await press(tester, find.byKey(const Key('confirm-delete-log')));
      expect(find.byKey(Key('log-$id')), findsNothing);
    }
    expect(find.byKey(const Key('add-log')), findsOneWidget);
  });

  testWidgets('tapping a day adds and edits a feeding log', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('day-2026-12-30')));
    await tester.pumpAndSettle();
    expect(find.text('Feeding Result'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Feeding Result')).dy,
      lessThan(tester.getTopLeft(find.text('Notes')).dy),
    );
    await tester.tap(find.byKey(const Key('add-log')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('log-note')), 'tray peanuts');
    await tester.tap(find.byKey(const Key('save-log')));
    await tester.pumpAndSettle();
    expect(find.text('Success'), findsWidgets);
    expect(find.textContaining('peanuts', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('add-log')), findsNothing);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('log-fail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-log')));
    await tester.pumpAndSettle();
    expect(find.text('Fail'), findsOneWidget);

    await press(tester, find.byKey(const Key('close-day')));
    expect(
      find.descendant(
        of: find.byKey(const Key('day-2026-12-30')),
        matching: find.byIcon(Icons.cancel),
      ),
      findsOneWidget,
    );
    expect(stat(tester, 'Days Fed:'), '1 / 30');
    expect(stat(tester, 'Fails:'), '1 (100%)');
  });

  testWidgets('month change updates the grid and stats', (tester) async {
    await open(
      tester,
      seed: [
        FeedLog(id: 'nov', at: DateTime(2026, 11, 4, 9), success: true),
      ],
    );
    expect(find.text('December 2026'), findsOneWidget);
    expect(stat(tester, 'Days Fed:'), '0 / 30');
    await tester.tap(find.byTooltip('Previous Month'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.byKey(const Key('day-2026-11-4')), findsOneWidget);
    expect(find.byKey(const Key('today')), findsNothing);
    expect(stat(tester, 'Days Fed:'), '1 / 30');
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
    var notes = <String, List<String>>{};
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
    final day = find.byKey(const Key('day-2026-12-30'));
    expect(find.byKey(const Key('note-mark-2026-12-30')), findsNothing);
    for (final text in ['first tray day', 'second note']) {
      await press(tester, day);
      await tester.enterText(find.byKey(const Key('day-note')), text);
      await tester.pump();
      await press(tester, find.byKey(const Key('save-day-note')));
      expect(find.byKey(const Key('day-sheet')), findsNothing);
      expect(find.text('Note saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }
    expect(notes['2026-12-30'], ['first tray day', 'second note']);
    expect(find.byKey(const Key('note-mark-2026-12-30')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show();
    await press(tester, day);
    expect(find.text('first tray day'), findsOneWidget);
    expect(find.text('second note'), findsOneWidget);
    await press(tester, find.byKey(const Key('delete-note-0')));
    expect(notes['2026-12-30'], ['second note']);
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
    await SharedPreferencesAsync().setString(
      'day_notes',
      '{"2026-12-29":"old note"}',
    );
    expect((await loadDayNotes())['2026-12-29'], ['old note']);
    await saveDayNotes({
      '2026-12-30': ['kept note', 'another'],
    });
    final loaded = await loadDayNotes();
    expect(loaded['2026-12-30'], ['kept note', 'another']);
  });
}

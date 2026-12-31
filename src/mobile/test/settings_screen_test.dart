import 'package:crowfeed/cache.dart';
import 'package:crowfeed/live_view/cameras.dart';
import 'package:crowfeed/live_view/machine_address.dart';
import 'package:crowfeed/settings/machine_settings.dart';
import 'package:crowfeed/settings/presets.dart';
import 'package:crowfeed/settings/setting_help.dart';
import 'package:crowfeed/settings/settings_screen.dart';
import 'package:crowfeed/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _start = MachineSettings(
  winRate: 50,
  foods: knownFoods,
  winVertical: true,
  winHorizontal: true,
  winDiagonal: false,
  totalRewardCutoff: 20,
  rollLimit: 10,
  machine: {
    'spin_ms': 7000,
    'column_stop_gap_ms': 2000,
    'result_pause_ms': 2000,
    'win_highlight_ms': 6000,
    'win_popup_ms': 10000,
    'display_width': 1000,
    'display_height': 700,
    'debounce_ms': 50,
  },
  mute: false,
);

void main() {
  late List<MachineSettings> saves;
  late int restarts;
  late int loads;
  late bool down;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    AppCache.instance = AppCache();
    saves = [];
    restarts = 0;
    loads = 0;
    down = false;
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveMachineAddress('10.0.0.5');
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
          loadSettings: (_) async {
            loads++;
            if (down) throw Exception('restarting');
            return saves.isEmpty ? _start : saves.last;
          },
          saveSettings: (_, settings) async {
            saves.add(settings);
            return settings;
          },
          loadStock: (_) async => throw Exception('no stock'),
          restartGame: (_) async {
            restarts++;
            down = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool canSave(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.byKey(const Key('save-settings')))
          .onPressed !=
      null;

  Future<void> type(WidgetTester tester, Finder field, String text) async {
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Finder labeled(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextField));

  testWidgets('every setting has an explanation that any tap closes', (
    tester,
  ) async {
    await open(tester);
    final popup = find.byKey(const Key('setting-help'));
    final all = [
      SettingHelp.mode,
      SettingHelp.winRate,
      SettingHelp.buttonAction,
      SettingHelp.playStart,
      SettingHelp.playCount,
      SettingHelp.playEnd,
      SettingHelp.foods,
      SettingHelp.winningRules,
      SettingHelp.horizontal,
      SettingHelp.vertical,
      SettingHelp.diagonal,
      SettingHelp.rewardCutoff,
      SettingHelp.rollLimit,
      ...SettingHelp.options.values,
      ...SettingHelp.sounds.values,
      SettingHelp.mute,
      SettingHelp.resolution,
      SettingHelp.defaultView,
      SettingHelp.wifiName,
      SettingHelp.wifiPassword,
      SettingHelp.sshKey,
      SettingHelp.restart,
    ];
    for (final help in all) {
      await press(tester, find.byKey(Key('info-${help.id}')));
      expect(popup, findsOneWidget, reason: help.id);
      expect(find.text(help.text), findsOneWidget);
      await tester.tap(find.text(help.text));
      await tester.pumpAndSettle();
      expect(popup, findsNothing, reason: help.id);
    }

    await press(tester, find.text('Spin Time (s)'));
    expect(popup, findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    await press(tester, find.text('Mute Sound'));
    expect(popup, findsOneWidget);
    await tester.tap(popup);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    await press(tester, find.byKey(const Key('input-spin_ms')));
    expect(popup, findsNothing);
    expect(canSave(tester), isFalse);
  });

  testWidgets('Save stays at the end of the Settings list', (tester) async {
    await open(tester);
    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    expect(
      tester.getRect(find.byKey(const Key('save-settings'))).top,
      greaterThan(viewport.bottom),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('save-settings')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('save-settings'))).bottom,
      lessThanOrEqualTo(viewport.bottom + 1),
    );
  });

  testWidgets('fields use the blue fill', (tester) async {
    await open(tester);
    final theme = Theme.of(tester.element(find.byType(SettingsScreen)));
    expect(theme.inputDecorationTheme.fillColor, Pixel.field);
    final field = tester.widget<TextField>(
      find.byKey(const Key('input-Win Rate')),
    );
    expect(
      field.decoration?.fillColor ?? theme.inputDecorationTheme.fillColor,
      Pixel.field,
    );
  });

  testWidgets('Save is enabled only while something differs', (tester) async {
    await open(tester);
    expect(canSave(tester), isFalse);

    final spin = find.byKey(const Key('input-spin_ms'));
    await type(tester, spin, '5');
    expect(canSave(tester), isTrue);
    await type(tester, spin, '7.0');
    expect(canSave(tester), isFalse);

    final food = find.byKey(const Key('food-grapes'));
    await press(tester, food);
    expect(canSave(tester), isTrue);
    await press(tester, food);
    expect(canSave(tester), isFalse);

    for (final label in ['Wi-Fi Name', 'Wi-Fi Password', 'SSH Private Key']) {
      await type(tester, labeled(label), 'changed');
      expect(canSave(tester), isTrue, reason: label);
      await type(tester, labeled(label), '');
      expect(canSave(tester), isFalse, reason: label);
    }

    await press(tester, find.text('Game Display'));
    await tester.tap(find.text('Main Camera').last);
    await tester.pumpAndSettle();
    expect(canSave(tester), isTrue);
    await press(tester, find.text('Main Camera'));
    await tester.tap(find.text('Game Display').last);
    await tester.pumpAndSettle();
    expect(canSave(tester), isFalse);

    final resolution = find.text('1000x700');
    expect(resolution, findsOneWidget);
    await press(tester, resolution);
    await tester.tap(find.text('1024x600').last);
    await tester.pumpAndSettle();
    expect(canSave(tester), isTrue);
    await press(tester, find.text('1024x600'));
    await press(tester, find.text('1000x700').last);
    expect(canSave(tester), isFalse);

    await press(tester, find.byKey(const Key('mute')));
    await press(tester, find.text('Save'));
    expect(saves.single.mute, isTrue);
    expect(canSave(tester), isFalse);
    expect(find.text('Settings saved.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Settings saved.'), findsNothing);
  });

  testWidgets('each mode info button opens the matching description and mapping', (
    tester,
  ) async {
    await open(tester);
    const modes = {
      'tray': 'Tray keeps the machine quiet',
      'button_pay': 'Button Pay drops the pay food',
      'short_slot': 'Short Slot keeps a 100% win rate',
      'full': 'Full uses the current slot timings',
      'custom': 'Custom means the saved settings no longer match',
    };
    for (final entry in modes.entries) {
      await tester.tap(find.byKey(Key('info-mode_${entry.key}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('setting-help')), findsOneWidget);
      expect(find.textContaining(entry.value), findsOneWidget);
      if (entry.key != 'custom') {
        expect(find.textContaining('Button Action:'), findsOneWidget);
        expect(
          find.textContaining('Pay Food:'),
          entry.key == 'tray' || entry.key == 'button_pay'
              ? findsOneWidget
              : findsNothing,
        );
        expect(find.textContaining('Start Animation & Sound:'), findsOneWidget);
        expect(find.textContaining('Win Rate:'), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('setting-help')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Pay Food shows only for Pay and None', (tester) async {
    await open(tester);
    final payFood = find.byKey(const Key('info-pay_food'));
    final action = find.byKey(const ValueKey('button-action:slot'));
    expect(payFood, findsNothing);
    expect(find.text('Roll Count Animation & Sound'), findsOneWidget);

    await press(tester, find.byKey(const Key('info-button_action')));
    for (final name in ['none', 'pay', 'slot']) {
      expect(find.byKey(Key('action-help-$name')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('setting-help')));
    await tester.pumpAndSettle();

    await press(tester, action);
    await tester.tap(find.byKey(const Key('option-Pay')));
    await tester.pumpAndSettle();
    expect(find.text(payFoodNote), findsOneWidget);
    await press(tester, payFood);
    expect(find.text(SettingHelp.payFood.text), findsOneWidget);
    await tester.tap(find.byKey(const Key('setting-help')));
    await tester.pumpAndSettle();

    await press(tester, find.byKey(const ValueKey('button-action:pay')));
    await tester.tap(find.byKey(const Key('option-None')));
    await tester.pumpAndSettle();
    expect(find.textContaining('only the picture'), findsOneWidget);
  });

  test('slot presets ignore Pay Food', () {
    for (final mode in ['short_slot', 'full']) {
      final filled = applyPreset(_start, mode).copyWith(payFood: 'grapes');
      expect(matchMode(filled), mode);
    }
    final pay = applyPreset(_start, 'button_pay').copyWith(payFood: 'grapes');
    expect(matchMode(pay), 'custom');
  });

  testWidgets('a preset fills the form and a later edit shows Custom', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Custom'), findsWidgets);
    await press(tester, find.text('Custom').first);
    await tester.tap(find.byKey(const Key('option-Button Pay')));
    await tester.pumpAndSettle();
    expect(find.text('Button Pay'), findsWidgets);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('input-Win Rate')))
          .controller!
          .text,
      '100',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('input-spin_ms')))
          .controller!
          .text,
      '0',
    );
    expect(
      tester.widget<PixelToggle>(find.byKey(const Key('food-peanuts'))).on,
      isTrue,
    );
    expect(
      tester.widget<PixelToggle>(find.byKey(const Key('food-grapes'))).on,
      isFalse,
    );
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('sound_lose'))).value,
      isFalse,
    );
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('sound_busy'))).value,
      isTrue,
    );
    expect(canSave(tester), isTrue);

    await press(tester, find.byKey(const Key('sound_lose')));
    expect(find.text('Custom'), findsWidgets);
    await press(tester, find.text('Save'));
    expect(saves.single.foods, ['peanuts']);
    expect(saves.single.winRate, 100);
    expect(saves.single.machine['spin_ms'], 0);
    expect(saves.single.buttonAction, 'pay');
    expect(saves.single.sounds['sound_lose'], isTrue);
    expect(saves.single.mode, 'custom');
  });

  testWidgets('Button Pay keeps cutoff 40 and Save still works', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveMachineAddress('10.0.0.5');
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
          loadSettings: (_) async =>
              _start.copyWith(totalRewardCutoff: 40, foods: knownFoods),
          saveSettings: (_, settings) async => saved = settings,
          loadStock: (_) async => const MachineStock(
            stock: {
              'peanuts': 10,
              'blueberries': 10,
              'grapes': 10,
              'mealworms': 10,
            },
            startingStock: 10,
            totalRewards: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, find.text('Custom').first);
    await tester.tap(find.byKey(const Key('option-Button Pay')));
    await tester.pumpAndSettle();
    expect(find.text('Button Pay'), findsWidgets);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('input-Reward Cutoff')))
          .controller!
          .text,
      '40',
    );
    await press(tester, find.text('Save'));
    expect(find.textContaining('Reward Cutoff must be'), findsNothing);
    expect(saved?.foods, ['peanuts']);
    expect(saved?.totalRewardCutoff, 40);
    expect(saved?.mode, 'button_pay');
    expect(find.text('Settings saved.'), findsOneWidget);
  });

  testWidgets('one food can stay selected and saved', (tester) async {
    await open(tester);
    for (final food in ['blueberries', 'grapes', 'mealworms']) {
      await press(tester, find.byKey(Key('food-$food')));
    }
    expect(find.text('Pick at least one food.'), findsNothing);
    await press(tester, find.text('Save'));
    expect(saves.single.foods, ['peanuts']);
    expect(find.text('Settings saved.'), findsOneWidget);
  });

  testWidgets('restart after saving asks first and reloads settings', (
    tester,
  ) async {
    await open(tester);
    final restart = find.byKey(const Key('restart-after-save'));
    await press(tester, restart);
    expect(canSave(tester), isTrue);

    await press(tester, find.text('Save'));
    expect(find.byType(PixelDialog), findsOneWidget);
    expect(find.text('Restart Game?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saves, isEmpty);
    expect(restarts, 0);

    await type(tester, find.byKey(const Key('input-debounce_ms')), '0.1');
    await press(tester, find.text('Save'));
    await tester.tap(find.text('Restart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(saves.single.machine['debounce_ms'], 100);
    expect(restarts, 1);
    expect(find.text('Restarting the game...'), findsOneWidget);

    final before = loads;
    await tester.pump(const Duration(seconds: 1));
    expect(loads, greaterThan(before));
    expect(find.text('Restarting the game...'), findsOneWidget);

    down = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Restarting the game...'), findsNothing);
    expect(find.text('Settings saved and game restarted.'), findsOneWidget);
    expect(tester.widget<Checkbox>(restart).value, isFalse);
    expect(canSave(tester), isFalse);
  });
}

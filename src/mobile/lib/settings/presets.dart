import 'machine_settings.dart';

/// Named training presets the Settings screen can fill.
const presetNames = ['tray', 'button_pay', 'short_slot', 'full', 'custom'];

const playFlags = ['play_start', 'play_count', 'play_end'];

const soundFlags = soundFlagKeys;

const _gameDefaults = <String, Object>{
  'win_rate': 75,
  'total_reward_cutoff': 40,
  'roll_limit': 10,
  'spin_ms': 7000,
  'column_stop_gap_ms': 2000,
  'result_pause_ms': 2000,
  'win_highlight_ms': 6000,
  'win_popup_ms': 10000,
  'pay_food': 'peanuts',
};

Map<String, bool> _sounds(Set<String> on) => {
  for (final key in soundFlags) key: on.contains(key),
};

/// Mapped fields for each named preset. Full leaves foods as saved.
final presetMaps = <String, Map<String, Object>>{
  'tray': {
    ..._gameDefaults,
    'button_action': 'none',
    'foods': const ['peanuts'],
    for (final key in playFlags) key: false,
    ..._sounds({'sound_drop', 'sound_out_of_food'}),
  },
  'button_pay': {
    ..._gameDefaults,
    'button_action': 'pay',
    'foods': const ['peanuts'],
    'win_rate': 100,
    'spin_ms': 0,
    for (final key in playFlags) key: false,
    ..._sounds({'sound_drop', 'sound_busy', 'sound_out_of_food'}),
  },
  'short_slot': {
    ..._gameDefaults,
    'spin_ms': 2500,
    'column_stop_gap_ms': 700,
    'result_pause_ms': 700,
    'win_highlight_ms': 2000,
    'win_popup_ms': 3000,
    'button_action': 'slot',
    'foods': const ['peanuts'],
    'win_rate': 100,
    for (final key in playFlags) key: false,
    ..._sounds({
      'sound_spin',
      'sound_column_stop',
      'sound_win',
      'sound_drop',
      'sound_busy',
      'sound_out_of_food',
    }),
  },
  'full': {
    ..._gameDefaults,
    'button_action': 'slot',
    for (final key in playFlags) key: true,
    ..._sounds(soundFlags.toSet()),
  },
};

String presetLabel(String mode) {
  return switch (mode) {
    'tray' => 'Tray',
    'button_pay' => 'Button Pay',
    'short_slot' => 'Short Slot',
    'full' => 'Full',
    _ => 'Custom',
  };
}

/// The preset this snapshot still matches, or custom.
String matchMode(MachineSettings settings) {
  for (final name in ['tray', 'button_pay', 'short_slot']) {
    if (_presetMatches(settings, presetMaps[name]!, ignoreFoods: false)) {
      return name;
    }
  }
  if (_presetMatches(settings, presetMaps['full']!, ignoreFoods: true)) {
    return 'full';
  }
  return 'custom';
}

/// Fill mapped fields from a named preset. Full keeps the saved foods.
MachineSettings applyPreset(MachineSettings current, String mode) {
  final mapped = presetMaps[mode];
  if (mapped == null) return current.copyWith(mode: matchMode(current));
  final machine = Map<String, int>.from(current.machine);
  for (final option in machineOptions) {
    final value = mapped[option.key];
    if (value is int) machine[option.key] = value;
  }
  final foods = mode == 'full'
      ? current.foods
      : [for (final food in mapped['foods'] as List) food as String];
  final next = current.copyWith(
    winRate: mapped['win_rate'] as int,
    foods: foods,
    totalRewardCutoff: mapped['total_reward_cutoff'] as int,
    rollLimit: mapped['roll_limit'] as int,
    buttonAction: mapped['button_action'] as String,
    payFood: mapped['pay_food'] as String,
    playStart: mapped['play_start'] as bool,
    playCount: mapped['play_count'] as bool,
    playEnd: mapped['play_end'] as bool,
    sounds: {for (final key in soundFlags) key: mapped[key] as bool},
    machine: machine,
  );
  return next.copyWith(mode: matchMode(next));
}

bool _presetMatches(
  MachineSettings settings,
  Map<String, Object> preset, {
  required bool ignoreFoods,
}) {
  if (!ignoreFoods) {
    final wanted = [for (final food in preset['foods'] as List) food as String];
    if (settings.foods.length != wanted.length ||
        !settings.foods.every(wanted.contains)) {
      return false;
    }
  }
  if (settings.winRate.round() != (preset['win_rate'] as num).round()) {
    return false;
  }
  if (settings.totalRewardCutoff != preset['total_reward_cutoff'] ||
      settings.rollLimit != preset['roll_limit'] ||
      settings.buttonAction != preset['button_action'] ||
      settings.payFood != preset['pay_food'] ||
      settings.playStart != preset['play_start'] ||
      settings.playCount != preset['play_count'] ||
      settings.playEnd != preset['play_end']) {
    return false;
  }
  for (final key in [
    'spin_ms',
    'column_stop_gap_ms',
    'result_pause_ms',
    'win_highlight_ms',
    'win_popup_ms',
  ]) {
    final have = settings.machine[key];
    if (have != null && have != preset[key]) return false;
    if (have == null) return false;
  }
  for (final key in soundFlags) {
    if (settings.sounds[key] != preset[key]) return false;
  }
  return true;
}

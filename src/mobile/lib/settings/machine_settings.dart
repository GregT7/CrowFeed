import 'dart:convert';
import 'dart:io';

/// Foods the machine can put on the reels.
const knownFoods = ['peanuts', 'blueberries', 'grapes', 'mealworms'];

const buttonActions = ['none', 'pay', 'slot'];

const soundFlagKeys = [
  'sound_start',
  'sound_count',
  'sound_spin',
  'sound_column_stop',
  'sound_win',
  'sound_lose',
  'sound_drop',
  'sound_busy',
  'sound_out_of_food',
  'sound_end',
];

/// A numeric machine setting and the range the machine accepts.
class MachineOption {
  const MachineOption(this.key, this.label, this.min, this.max);

  final String key;
  final String label;
  final int min;
  final int max;

  /// Stored on the machine in milliseconds and shown in seconds.
  bool get isTime => key.endsWith('_ms');

  /// The text shown for a stored [value].
  String format(int value) {
    if (!isTime) return '$value';
    final seconds = (value / 1000).toStringAsFixed(3);
    return seconds.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  /// The stored value for typed [text], or null when it is not a number.
  int? parse(String text) {
    final typed = text.trim();
    if (!isTime) return int.tryParse(typed);
    final seconds = double.tryParse(typed.replaceAll(',', '.'));
    if (seconds == null || !seconds.isFinite) return null;
    return (seconds * 1000).round();
  }
}

const timingOptions = [
  MachineOption('spin_ms', 'Spin Time (s)', 0, 30000),
  MachineOption('column_stop_gap_ms', 'Column Stop Gap (s)', 0, 10000),
  MachineOption('result_pause_ms', 'Result Pause (s)', 0, 30000),
  MachineOption('win_highlight_ms', 'Win Highlight (s)', 0, 60000),
  MachineOption('win_popup_ms', 'Win Popup (s)', 0, 60000),
];

/// These take effect the next time the machine starts.
const startupOptions = [
  MachineOption('display_width', 'Display Width', 640, 3840),
  MachineOption('display_height', 'Display Height', 400, 2160),
  MachineOption('debounce_ms', 'Button Debounce (s)', 0, 1000),
];

const machineOptions = [...timingOptions, ...startupOptions];

/// Display sizes offered as (width, height).
const displayResolutions = [
  (640, 400),
  (800, 480),
  (800, 600),
  (1024, 600),
  (1024, 768),
  (1280, 720),
  (1280, 800),
  (1280, 1024),
  (1366, 768),
  (1600, 900),
  (1920, 1080),
  (1920, 1200),
  (2560, 1440),
  (3840, 2160),
];

/// Operator settings stored on the machine.
class MachineSettings {
  const MachineSettings({
    required this.winRate,
    required this.foods,
    required this.winVertical,
    required this.winHorizontal,
    required this.winDiagonal,
    required this.totalRewardCutoff,
    required this.rollLimit,
    this.machine = const {},
    this.mute,
    this.buttonAction = 'slot',
    this.payFood = 'peanuts',
    this.playStart = true,
    this.playCount = true,
    this.playEnd = true,
    this.sounds = const {
      'sound_start': true,
      'sound_count': true,
      'sound_spin': true,
      'sound_column_stop': true,
      'sound_win': true,
      'sound_lose': true,
      'sound_drop': true,
      'sound_busy': true,
      'sound_out_of_food': true,
      'sound_end': true,
    },
    this.mode = 'custom',
  });

  final num winRate;
  final List<String> foods;
  final bool winVertical;
  final bool winHorizontal;
  final bool winDiagonal;
  final int totalRewardCutoff;
  final int rollLimit;

  /// Values for [machineOptions] that the machine reported.
  final Map<String, int> machine;
  final bool? mute;
  final String buttonAction;
  final String payFood;
  final bool playStart;
  final bool playCount;
  final bool playEnd;
  final Map<String, bool> sounds;
  final String mode;

  factory MachineSettings.fromJson(Map<String, dynamic> json) {
    return MachineSettings(
      machine: {
        for (final option in machineOptions)
          if (json[option.key] is num)
            option.key: (json[option.key] as num).toInt(),
      },
      mute: json['mute'] as bool?,
      winRate: json['win_rate'] as num,
      foods: [for (final food in json['foods'] as List) food as String],
      winVertical: json['win_vertical'] as bool,
      winHorizontal: json['win_horizontal'] as bool,
      winDiagonal: json['win_diagonal'] as bool,
      totalRewardCutoff: json['total_reward_cutoff'] as int,
      rollLimit: json['roll_limit'] as int,
      buttonAction: json['button_action'] as String? ?? 'slot',
      payFood: json['pay_food'] as String? ?? 'peanuts',
      playStart: json['play_start'] as bool? ?? true,
      playCount: json['play_count'] as bool? ?? true,
      playEnd: json['play_end'] as bool? ?? true,
      sounds: {
        for (final key in soundFlagKeys) key: json[key] as bool? ?? true,
      },
      mode: json['mode'] as String? ?? 'custom',
    );
  }

  Map<String, dynamic> toJson() => {
    'win_rate': winRate,
    'foods': foods,
    'win_vertical': winVertical,
    'win_horizontal': winHorizontal,
    'win_diagonal': winDiagonal,
    'total_reward_cutoff': totalRewardCutoff,
    'roll_limit': rollLimit,
    'button_action': buttonAction,
    'pay_food': payFood,
    'play_start': playStart,
    'play_count': playCount,
    'play_end': playEnd,
    ...sounds,
    ...machine,
    if (mute != null) 'mute': mute,
    'mode': mode,
  };

  MachineSettings copyWith({
    num? winRate,
    List<String>? foods,
    bool? winVertical,
    bool? winHorizontal,
    bool? winDiagonal,
    int? totalRewardCutoff,
    int? rollLimit,
    Map<String, int>? machine,
    bool? mute,
    String? buttonAction,
    String? payFood,
    bool? playStart,
    bool? playCount,
    bool? playEnd,
    Map<String, bool>? sounds,
    String? mode,
  }) {
    return MachineSettings(
      machine: machine ?? this.machine,
      mute: mute ?? this.mute,
      winRate: winRate ?? this.winRate,
      foods: foods ?? this.foods,
      winVertical: winVertical ?? this.winVertical,
      winHorizontal: winHorizontal ?? this.winHorizontal,
      winDiagonal: winDiagonal ?? this.winDiagonal,
      totalRewardCutoff: totalRewardCutoff ?? this.totalRewardCutoff,
      rollLimit: rollLimit ?? this.rollLimit,
      buttonAction: buttonAction ?? this.buttonAction,
      payFood: payFood ?? this.payFood,
      playStart: playStart ?? this.playStart,
      playCount: playCount ?? this.playCount,
      playEnd: playEnd ?? this.playEnd,
      sounds: sounds ?? this.sounds,
      mode: mode ?? this.mode,
    );
  }
}

/// Food servings left in the machine.
class MachineStock {
  const MachineStock({
    required this.stock,
    required this.startingStock,
    required this.totalRewards,
    this.loaded = const {},
  });

  final Map<String, int> stock;

  /// Servings of each food when its hopper was last filled.
  final Map<String, int> loaded;

  /// Servings left out of those loaded, such as `5/7`.
  String ratio(String food) {
    final left = of(food);
    final full = loaded[food] ?? startingStock;
    return '$left/${full < left ? left : full}';
  }
  final int startingStock;
  final int totalRewards;

  int of(String food) => stock[food] ?? startingStock;

  int left(Iterable<String> foods) =>
      foods.fold(0, (sum, food) => sum + of(food));

  factory MachineStock.fromJson(Map<String, dynamic> json) {
    final raw = json['stock'] as Map;
    final loaded = json['loaded'];
    return MachineStock(
      loaded: {
        if (loaded is Map)
          for (final entry in loaded.entries)
            '${entry.key}': (entry.value as num).toInt(),
      },
      stock: {
        for (final entry in raw.entries)
          '${entry.key}': (entry.value as num).toInt(),
      },
      startingStock: (json['starting_stock'] as num? ?? 0).toInt(),
      totalRewards: (json['total_rewards'] as num? ?? 0).toInt(),
    );
  }
}

/// Reads stock from the machine's `GET /stock`.
Future<MachineStock> loadMachineStock(Uri machine) async {
  final json = await _send(machine, 'GET', null, '/stock');
  return MachineStock.fromJson(json);
}

const _patience = Duration(seconds: 5);

/// Reads settings from the machine's `GET /settings`.
Future<MachineSettings> loadMachineSettings(Uri machine) async {
  final json = await _send(machine, 'GET');
  return MachineSettings.fromJson(json);
}

/// Writes settings with `PUT /settings` and returns what the machine stored.
Future<MachineSettings> saveMachineSettings(
  Uri machine,
  MachineSettings settings,
) async {
  final json = await _send(machine, 'PUT', settings.toJson());
  return MachineSettings.fromJson(json);
}

/// Writes current stock with `PUT /stock` and returns what the machine stored.
Future<MachineStock> saveMachineStock(
  Uri machine,
  Map<String, int> stock,
) async {
  final json = await _send(machine, 'PUT', {'stock': stock}, '/stock');
  return MachineStock.fromJson(json);
}

/// Asks the machine to restart the game with `POST /restart`.
Future<void> restartMachine(Uri machine) async {
  await _send(machine, 'POST', null, '/restart');
}

Future<Map<String, dynamic>> _send(
  Uri machine,
  String method, [
  Map<String, dynamic>? body,
  String path = '/settings',
]) async {
  final client = HttpClient()..connectionTimeout = _patience;
  try {
    final request = await client.openUrl(method, machine.resolve(path));
    request.headers.contentType = ContentType.json;
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close().timeout(_patience);
    final text = await utf8.decodeStream(response);
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The machine did not return settings');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        decoded['error'] as String? ??
            'settings returned ${response.statusCode}',
      );
    }
    return decoded;
  } finally {
    client.close(force: true);
  }
}

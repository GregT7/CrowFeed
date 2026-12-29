import 'dart:convert';
import 'dart:io';

/// Foods the machine can put on the reels.
const knownFoods = ['peanuts', 'blueberries', 'grapes', 'mealworms'];

/// A numeric machine setting and the range the machine accepts.
class MachineOption {
  const MachineOption(this.key, this.label, this.min, this.max);

  final String key;
  final String label;
  final int min;
  final int max;
}

const timingOptions = [
  MachineOption('spin_ms', 'Spin Time (ms)', 500, 30000),
  MachineOption('column_stop_gap_ms', 'Column Stop Gap (ms)', 0, 10000),
  MachineOption('result_pause_ms', 'Result Pause (ms)', 0, 30000),
  MachineOption('win_highlight_ms', 'Win Highlight (ms)', 0, 60000),
  MachineOption('win_popup_ms', 'Win Popup (ms)', 0, 60000),
];

/// These take effect the next time the machine starts.
const startupOptions = [
  MachineOption('starting_stock', 'Starting Stock', 1, 1000),
  MachineOption('display_width', 'Display Width', 640, 3840),
  MachineOption('display_height', 'Display Height', 400, 2160),
  MachineOption('debounce_ms', 'Button Debounce (ms)', 0, 1000),
];

const machineOptions = [...timingOptions, ...startupOptions];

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
    ...machine,
    if (mute != null) 'mute': mute,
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
    );
  }
}

/// Food servings left in the machine.
class MachineStock {
  const MachineStock({
    required this.stock,
    required this.startingStock,
    required this.totalRewards,
  });

  final Map<String, int> stock;
  final int startingStock;
  final int totalRewards;

  int of(String food) => stock[food] ?? startingStock;

  int left(Iterable<String> foods) =>
      foods.fold(0, (sum, food) => sum + of(food));

  factory MachineStock.fromJson(Map<String, dynamic> json) {
    final raw = json['stock'] as Map;
    return MachineStock(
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

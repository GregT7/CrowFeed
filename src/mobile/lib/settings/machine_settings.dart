import 'dart:convert';
import 'dart:io';

/// Foods the machine can put on the reels.
const knownFoods = ['peanuts', 'blueberries', 'grapes', 'mealworms'];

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
  });

  final num winRate;
  final List<String> foods;
  final bool winVertical;
  final bool winHorizontal;
  final bool winDiagonal;
  final int totalRewardCutoff;
  final int rollLimit;

  factory MachineSettings.fromJson(Map<String, dynamic> json) {
    return MachineSettings(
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
  };

  MachineSettings copyWith({
    num? winRate,
    List<String>? foods,
    bool? winVertical,
    bool? winHorizontal,
    bool? winDiagonal,
    int? totalRewardCutoff,
    int? rollLimit,
  }) {
    return MachineSettings(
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
]) async {
  final client = HttpClient()..connectionTimeout = _patience;
  try {
    final request = await client.openUrl(method, machine.resolve('/settings'));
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

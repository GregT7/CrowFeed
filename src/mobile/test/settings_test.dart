import 'dart:convert';
import 'dart:io';

import 'package:crowfeed/settings/machine_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settings JSON round-trips', () {
    const settings = MachineSettings(
      winRate: 40,
      foods: ['peanuts', 'grapes'],
      winVertical: true,
      winHorizontal: false,
      winDiagonal: true,
      totalRewardCutoff: 12,
      rollLimit: 7,
    );
    expect(MachineSettings.fromJson(settings.toJson()).foods, [
      'peanuts',
      'grapes',
    ]);
    expect(MachineSettings.fromJson(settings.toJson()).winDiagonal, isTrue);
  });

  test('timing shows seconds and stores milliseconds', () {
    final spin = timingOptions.first;
    expect(spin.format(7000), '7');
    expect(spin.format(10000), '10');
    expect(spin.format(1500), '1.5');
    expect(spin.format(50), '0.05');
    expect(spin.format(0), '0');
    expect(spin.parse('0.05'), 50);
    expect(spin.parse('.5'), 500);
    expect(spin.parse('1,25'), 1250);
    expect(spin.parse('4.'), 4000);
    expect(spin.parse(''), isNull);
    for (final option in machineOptions.where((o) => o.isTime)) {
      for (final ms in [option.min, option.max, 1, 999, 1234]) {
        expect(option.parse(option.format(ms)), ms);
      }
    }
  });

  test('display resolutions stay within the allowed ranges', () {
    for (final (width, height) in displayResolutions) {
      expect(width, inInclusiveRange(640, 3840));
      expect(height, inInclusiveRange(400, 2160));
    }
  });

  test('restart posts to the machine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final calls = <String>[];
    server.listen((request) async {
      calls.add('${request.method} ${request.uri.path}');
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'status': 'restarting'}));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    await restartMachine(Uri.parse('http://127.0.0.1:${server.port}'));
    expect(calls, ['POST /restart']);
  });

  test('reads and writes settings on the machine', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var stored = <String, dynamic>{
      'win_rate': 75,
      'foods': ['peanuts', 'blueberries', 'grapes', 'mealworms'],
      'win_vertical': true,
      'win_horizontal': true,
      'win_diagonal': false,
      'total_reward_cutoff': 40,
      'roll_limit': 10,
    };
    server.listen((request) async {
      if (request.method == 'PUT') {
        stored = Map<String, dynamic>.from(
          jsonDecode(await utf8.decodeStream(request)) as Map,
        );
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(stored));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));

    final machine = Uri.parse('http://127.0.0.1:${server.port}');
    final loaded = await loadMachineSettings(machine);
    expect(loaded.winRate, 75);

    final saved = await saveMachineSettings(
      machine,
      loaded.copyWith(winRate: 10, winDiagonal: true, rollLimit: 4),
    );
    expect(saved.winRate, 10);
    expect(saved.winDiagonal, isTrue);
    expect(saved.rollLimit, 4);
  });
}
